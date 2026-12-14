import argparse
import hashlib
import os
import re
import shutil
import struct
import subprocess
import sys

TYPES = {"vertex": 0x8B31, "fragment": 0x8B30}
HEADER = re.compile(rb"=== (vertex|fragment) ([0-9a-f]{64}) (\d+)\n")


def log(report, text):
    print(text)
    report.append(text)


def parse_misses(data):
    found = []
    for variant in (data, data.replace(b"\r\n", b"\n")):
        for match in HEADER.finditer(variant):
            kind, digest, length = match.group(1).decode(), match.group(2).decode(), int(match.group(3))
            source = variant[match.end():match.end() + length]
            if hashlib.sha256(source).hexdigest() == digest:
                found.append((kind, digest, source))
    unique = {}
    for kind, digest, source in found:
        unique[(kind, digest)] = source
    headers = len(HEADER.findall(data.replace(b"\r\n", b"\n")))
    return unique, headers


def import_misses(library, report):
    misses = os.path.join(library, "misses")
    sources = os.path.join(library, "sources")
    os.makedirs(misses, exist_ok=True)
    os.makedirs(sources, exist_ok=True)
    added = 0
    for name in sorted(os.listdir(misses)):
        path = os.path.join(misses, name)
        if not os.path.isfile(path):
            continue
        entries, headers = parse_misses(open(path, "rb").read())
        log(report, "  %s: %d shaders listed, %d verified by hash" % (name, headers, len(entries)))
        for (kind, digest), source in entries.items():
            target = os.path.join(sources, "%s_%s.glsl" % (kind, digest))
            if not os.path.exists(target):
                open(target, "wb").write(source)
                added += 1
                log(report, "    new %s %s (%d bytes)" % (kind, digest[:16], len(source)))
    return added


POSITION_USE = re.compile(r"(?<![\w.])openfl_Position\b")


def fix_position(text):
    """OpenFL is 2D: drawQuads feeds openfl_Position with 2 floats and Piglet leaves z/w undefined.
    Rebuild the vector with z=0, w=1 everywhere it is read (the declaration stays as is)."""
    out = []
    for line in text.split("\n"):
        if re.match(r"^\s*attribute\b", line):
            out.append(line)
        else:
            out.append(POSITION_USE.sub("vec4(openfl_Position.xy, 0.0, 1.0)", line))
    return "\n".join(out)


def prepare(source_bytes, clang, work, stage=None):
    text = source_bytes.decode("latin1")
    if text.startswith("﻿") or text.startswith("\xef\xbb\xbf"):
        text = text[3:] if text.startswith("\xef\xbb\xbf") else text[1:]
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    lines = [line for line in text.split("\n") if not re.match(r"^\s*#\s*(version|extension)\b", line)]
    raw = os.path.join(work, "input.raw.c")
    open(raw, "w", encoding="latin1", newline="\n").write("\n".join(lines) + "\n")
    result = subprocess.run([clang, "-E", "-P", "-x", "c", "-DGL_ES=1", "-DGL_FRAGMENT_PRECISION_HIGH=1", raw],
                            capture_output=True, text=True, encoding="latin1")
    if result.returncode:
        raise RuntimeError("preprocessor: " + result.stderr.strip()[-600:])
    text = result.stdout
    text = re.sub(r"\bvoid\s+main\s*\(\s*void\s*\)", "void main()", text)
    text = re.sub(r"\b([A-Za-z_]\w*)[ \t]+\(", r"\1(", text)
    if stage == "vertex":
        text = fix_position(text)
    return text


def compile_one(repo, env, prepared, stage, work):
    ext = ".vert" if stage == "vertex" else ".frag"
    src = os.path.join(work, "shader" + ext)
    out = os.path.join(work, "shader" + ext + ".sb")
    open(src, "w", encoding="latin1", newline="\n").write(prepared)
    if os.path.exists(out):
        os.remove(out)
    result = subprocess.run([sys.executable, os.path.join(repo, "tools", "shadersbC.py"), src, "-o", out],
                            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env, cwd=repo)
    if result.returncode or not os.path.exists(out):
        lines = [l for l in (result.stdout + result.stderr).splitlines()
                 if "error" in l.lower() and "deprecated" not in l]
        raise RuntimeError("; ".join(lines[:6]) or (result.stdout + result.stderr).strip()[-600:])
    asm_path = os.path.join(out + ".work", "shader.s")
    if os.path.exists(asm_path):
        asm = open(asm_path, encoding="utf-8", errors="replace").read()
        calls = sorted(set(re.findall(r"s_add_u32\s+s\d+,\s*s\d+,\s*(\w+)@rel32@lo", asm)))
        scratch = re.search(r"ScratchSize:\s*(\d+)", asm)
        if calls:
            raise RuntimeError("calls functions with no GPU implementation (add them to shaders/lmvlib.h): " + ", ".join(calls))
        if scratch and int(scratch.group(1)) > 0:
            raise RuntimeError("needs %s bytes of scratch memory, which the PS4 shader frame does not set up" % scratch.group(1))
    return open(out, "rb").read()


UNIFORM = re.compile(r"\buniform\s+(?:(?:lowp|mediump|highp)\s+)?(\w+)\s+(\w+)\s*(?:\[\s*(\d+)\s*\])?\s*;")
ROW_CODE = {"float": 0x00, "vec2": 0x01, "vec3": 0x02, "vec4": 0x03, "mat2": 0x03, "mat3": 0x03, "mat4": 0x03, "bool": 0x93}


def fix_metadata(repo, blob, prepared):
    """Match the uniform descriptions written by Sony's compiler (seen in OrbisGL binaries):
    bool is element type 0x93 with 4 bytes, each constant row carries its own type, last element field is 0."""
    sys.path.insert(0, os.path.join(repo, "tools"))
    import sbformat
    types = {m.group(2): m.group(1) for m in UNIFORM.finditer(prepared)}
    data = sbformat.parse_blob(blob + b"\0\0\0\0")
    meta = data["program"]["meta"]
    for element in meta["elems"]:
        raw = element["raw"]
        if types.get(element["name"]) == "bool":
            raw[0] = (raw[0] & ~0xFF) | 0x93
            raw[2] = 4
        raw[6] = 0
    for const in meta["consts"]:
        base = const["name"].split("[")[0]
        code = ROW_CODE.get(types.get(base, ""))
        if code is not None:
            const["raw"][2] = 0x00160000 | (code << 8)
    fixed = sbformat.pack_blob(data)[:-4]
    sbformat.parse_blob(fixed + b"\0\0\0\0")
    return fixed


def read_cache(path):
    data = open(path, "rb").read()
    count = struct.unpack_from("<i", data, 0)[0]
    offset, entries = 4, []
    for _ in range(count):
        kind = struct.unpack_from("<i", data, offset)[0]
        digest = data[offset + 4:offset + 36]
        length = struct.unpack_from("<i", data, offset + 36)[0]
        offset += 40
        entries.append((kind, digest, data[offset:offset + length]))
        offset += length
    return entries


def write_cache(path, entries):
    out = [struct.pack("<i", len(entries))]
    for kind, digest, blob in entries:
        out.append(struct.pack("<i", kind) + digest + struct.pack("<i", len(blob)) + blob)
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    open(path, "wb").write(b"".join(out))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", required=True)
    parser.add_argument("--llvm", required=True)
    parser.add_argument("--library", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--merge", action="append", default=[])
    args = parser.parse_args()

    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass

    report = []
    library = os.path.abspath(args.library)
    build = os.path.join(library, "build")
    if os.path.isdir(build):
        shutil.rmtree(build)
    os.makedirs(build)
    os.makedirs(os.path.join(library, "overrides"), exist_ok=True)

    exe = ".exe" if os.name == "nt" else ""
    clang = os.path.join(args.llvm, "clang" + exe)
    env = dict(os.environ)
    env["PATH"] = args.llvm + os.pathsep + env.get("PATH", "")

    log(report, "[ importing shader_misses files ]")
    added = import_misses(library, report)
    log(report, "  %d new sources" % added)

    log(report, "")
    log(report, "[ compiling ]")
    entries, failed = [], []
    sources = os.path.join(library, "sources")
    for name in sorted(os.listdir(sources)):
        match = re.match(r"^(vertex|fragment)_([0-9a-f]{64})\.glsl$", name)
        if not match:
            continue
        stage, digest = match.group(1), match.group(2)
        original = open(os.path.join(sources, name), "rb").read()
        if hashlib.sha256(original).hexdigest() != digest:
            log(report, "  %s: hash mismatch, file was modified, skipped" % name)
            failed.append(name)
            continue
        work = os.path.join(build, "%s_%s" % (stage, digest[:16]))
        os.makedirs(work)
        override = os.path.join(library, "overrides", digest[:16] + ".glsl")
        try:
            if os.path.exists(override):
                prepared = prepare(open(override, "rb").read(), clang, work, stage)
                origin = "override"
            else:
                prepared = prepare(original, clang, work, stage)
                origin = "auto"
            blob = compile_one(os.path.abspath(args.repo), env, prepared, stage, work)
            blob = fix_metadata(os.path.abspath(args.repo), blob, prepared)
            entries.append((TYPES[stage], bytes.fromhex(digest), blob))
            log(report, "  OK    %-8s %s  %-8s %5d bytes" % (stage, digest[:16], origin, len(blob)))
        except Exception as error:
            failed.append(name)
            log(report, "  FAIL  %-8s %s  %s" % (stage, digest[:16], str(error)[:400]))

    merged = []
    known = {digest for _, digest, _ in entries}
    for path in args.merge:
        if os.path.exists(path):
            extra = [e for e in read_cache(path) if e[1] not in known]
            merged += extra
            log(report, "  merged %d entries from %s" % (len(extra), path))

    write_cache(args.out, merged + entries)
    log(report, "")
    log(report, "cache: %s, %d entries (%d compiled, %d merged), %d failed" % (args.out, len(merged) + len(entries), len(entries),
                                                                         len(merged), len(failed)))
    open(os.path.join(build, "report.txt"), "w", encoding="utf-8").write("\n".join(report) + "\n")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
