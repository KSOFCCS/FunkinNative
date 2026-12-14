#pragma once

#include "Gpu.hpp"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <vector>

// Precompiled shader cache for retail Piglet, which has no GLSL compiler.
// File format and SHA-256 keying follow OrbisGL (MIT, Copyright (c) 2023 Marcus Andre):
//   int32 count, then per entry: int32 type, 32-byte SHA-256 of the UTF-8 source,
//   int32 length, binary for glShaderBinary format 0.

namespace ShaderCache {

constexpr const char* kPackagePath = "/app0/shaders/cache.bin";
constexpr const char* kUserPath = "/data/FridayNative/shader_cache.bin";
constexpr const char* kMissPath = "/data/FridayNative/shader_misses.txt";
constexpr GLenum kBinaryFormat = 0;
constexpr size_t kMaxBinary = 5 * 1024 * 1024;

typedef void (*GetShaderBinaryFn)(GLuint, GLsizei, GLsizei*, GLenum*, void*);

enum class Result { Cached, Compiled, Missing, Failed };

struct Entry {
    int32_t type = 0;
    unsigned char hash[32] = {0};
    std::vector<unsigned char> data;
    bool user = false;
};

inline std::vector<Entry> g_entries;
inline std::vector<std::vector<unsigned char>> g_reported;
inline bool g_has_compiler = false;
inline GetShaderBinaryFn g_get_binary = nullptr;
inline int g_hits = 0;
inline int g_compiled = 0;
inline int g_misses = 0;
inline int g_failures = 0;

class Sha256 {
public:
    Sha256() {
        static const uint32_t init[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                                         0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
        memcpy(state_, init, sizeof(state_));
    }

    void Update(const void* data, size_t size) {
        const unsigned char* p = (const unsigned char*)data;
        total_ += size;
        while (size > 0) {
            const size_t take = size < 64 - used_ ? size : 64 - used_;
            memcpy(block_ + used_, p, take);
            used_ += take;
            p += take;
            size -= take;
            if (used_ == 64) {
                Transform(block_);
                used_ = 0;
            }
        }
    }

    void Final(unsigned char out[32]) {
        const uint64_t bits = total_ * 8;
        const unsigned char pad = 0x80;
        const unsigned char zero = 0;
        Update(&pad, 1);
        while (used_ != 56) Update(&zero, 1);
        unsigned char length[8];
        for (int i = 0; i < 8; ++i) length[i] = (unsigned char)(bits >> (56 - i * 8));
        Update(length, 8);
        for (int i = 0; i < 8; ++i) {
            out[i * 4] = (unsigned char)(state_[i] >> 24);
            out[i * 4 + 1] = (unsigned char)(state_[i] >> 16);
            out[i * 4 + 2] = (unsigned char)(state_[i] >> 8);
            out[i * 4 + 3] = (unsigned char)state_[i];
        }
    }

private:
    static uint32_t Rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

    void Transform(const unsigned char* block) {
        static const uint32_t k[64] = {
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
            0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
            0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
            0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
            0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
            0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
            0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
            0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
            0xc67178f2};
        uint32_t w[64];
        for (int i = 0; i < 16; ++i) {
            w[i] = ((uint32_t)block[i * 4] << 24) | ((uint32_t)block[i * 4 + 1] << 16) |
                   ((uint32_t)block[i * 4 + 2] << 8) | (uint32_t)block[i * 4 + 3];
        }
        for (int i = 16; i < 64; ++i) {
            const uint32_t s0 = Rotr(w[i - 15], 7) ^ Rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
            const uint32_t s1 = Rotr(w[i - 2], 17) ^ Rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }
        uint32_t a = state_[0], b = state_[1], c = state_[2], d = state_[3];
        uint32_t e = state_[4], f = state_[5], g = state_[6], h = state_[7];
        for (int i = 0; i < 64; ++i) {
            const uint32_t s1 = Rotr(e, 6) ^ Rotr(e, 11) ^ Rotr(e, 25);
            const uint32_t ch = (e & f) ^ (~e & g);
            const uint32_t t1 = h + s1 + ch + k[i] + w[i];
            const uint32_t s0 = Rotr(a, 2) ^ Rotr(a, 13) ^ Rotr(a, 22);
            const uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
            const uint32_t t2 = s0 + maj;
            h = g;
            g = f;
            f = e;
            e = d + t1;
            d = c;
            c = b;
            b = a;
            a = t1 + t2;
        }
        state_[0] += a;
        state_[1] += b;
        state_[2] += c;
        state_[3] += d;
        state_[4] += e;
        state_[5] += f;
        state_[6] += g;
        state_[7] += h;
    }

    uint32_t state_[8];
    unsigned char block_[64] = {0};
    size_t used_ = 0;
    uint64_t total_ = 0;
};

inline void Hash(const void* data, size_t size, unsigned char out[32]) {
    Sha256 sha;
    sha.Update(data, size);
    sha.Final(out);
}

inline void HashHex(const unsigned char* hash, char* out, int bytes = 32) {
    static const char* digits = "0123456789abcdef";
    for (int i = 0; i < bytes; ++i) {
        out[i * 2] = digits[hash[i] >> 4];
        out[i * 2 + 1] = digits[hash[i] & 15];
    }
    out[bytes * 2] = 0;
}

inline const Entry* Find(GLenum type, const unsigned char* hash) {
    for (const Entry& e : g_entries) {
        if ((GLenum)e.type == type && memcmp(e.hash, hash, 32) == 0) return &e;
    }
    return nullptr;
}

inline bool Add(GLenum type, const unsigned char* hash, const unsigned char* data, size_t size,
                bool user) {
    if (!data || size == 0 || size > kMaxBinary || Find(type, hash)) return false;
    Entry e;
    e.type = (int32_t)type;
    memcpy(e.hash, hash, 32);
    e.data.assign(data, data + size);
    e.user = user;
    g_entries.push_back(e);
    return true;
}

inline int LoadFile(const char* path, bool user) {
    FILE* file = fopen(path, "rb");
    if (!file) {
        Log::Value(path, "not found");
        return -1;
    }
    fseek(file, 0, SEEK_END);
    const long size = ftell(file);
    fseek(file, 0, SEEK_SET);
    std::vector<unsigned char> bytes(size > 0 ? (size_t)size : 0);
    const size_t read = size > 0 ? fread(bytes.data(), 1, (size_t)size, file) : 0;
    fclose(file);
    if (size < 4 || read != (size_t)size) {
        Log::Warn("shader cache %s unreadable (%ld bytes)", path, size);
        return -1;
    }

    int32_t count = 0;
    memcpy(&count, bytes.data(), 4);
    size_t offset = 4;
    int added = 0;
    int parsed = 0;
    for (int i = 0; i < count; ++i) {
        if (offset + 40 > bytes.size()) break;
        int32_t type = 0;
        int32_t length = 0;
        memcpy(&type, bytes.data() + offset, 4);
        const unsigned char* hash = bytes.data() + offset + 4;
        memcpy(&length, bytes.data() + offset + 36, 4);
        offset += 40;
        if (length <= 0 || offset + (size_t)length > bytes.size()) break;
        if (Add((GLenum)type, hash, bytes.data() + offset, (size_t)length, user)) ++added;
        offset += (size_t)length;
        ++parsed;
    }
    if (parsed != count || offset != bytes.size()) {
        Log::Warn("shader cache %s: %d of %d entries parsed, %zu bytes left", path, parsed, count,
                  bytes.size() - offset);
    }
    Log::Value(path, "%d entries, %d new", parsed, added);
    return added;
}

inline bool SaveUser() {
    int count = 0;
    for (const Entry& e : g_entries) {
        if (e.user) ++count;
    }
    sceKernelMkdir("/data/FridayNative", 0777);
    FILE* file = fopen(kUserPath, "wb");
    if (!file) {
        Log::Warn("could not write %s", kUserPath);
        return false;
    }
    const int32_t total = count;
    fwrite(&total, 4, 1, file);
    for (const Entry& e : g_entries) {
        if (!e.user) continue;
        const int32_t length = (int32_t)e.data.size();
        fwrite(&e.type, 4, 1, file);
        fwrite(e.hash, 1, 32, file);
        fwrite(&length, 4, 1, file);
        fwrite(e.data.data(), 1, e.data.size(), file);
    }
    fclose(file);
    return true;
}

inline void RecordMiss(GLenum type, const unsigned char* hash, const char* source) {
    for (const auto& reported : g_reported) {
        if (memcmp(reported.data(), hash, 32) == 0) return;
    }
    g_reported.emplace_back(hash, hash + 32);

    char hex[65];
    HashHex(hash, hex);
    Log::Warn("shader not in cache: %s %s", type == GL_VERTEX_SHADER ? "vertex" : "fragment",
              hex);

    sceKernelMkdir("/data/FridayNative", 0777);
    FILE* file = fopen(kMissPath, "ab");
    if (!file) return;
    fprintf(file, "=== %s %s %zu\n", type == GL_VERTEX_SHADER ? "vertex" : "fragment", hex,
            strlen(source));
    fwrite(source, 1, strlen(source), file);
    fprintf(file, "\n=== end\n");
    fclose(file);
}

inline bool BinaryToShader(GLuint shader, const Entry& entry) {
    while (glGetError() != GL_NO_ERROR) {
    }
    glShaderBinary(1, &shader, kBinaryFormat, entry.data.data(), (GLsizei)entry.data.size());
    const GLenum error = glGetError();
    GLint status = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &status);
    return error == GL_NO_ERROR && status != 0;
}

// Replacement for glShaderSource + glCompileShader. The caller checks
// GL_COMPILE_STATUS as usual; Missing leaves the shader uncompiled.
inline Result Compile(GLuint shader, GLenum type, const char* source) {
    unsigned char hash[32];
    Hash(source, strlen(source), hash);

    if (const Entry* entry = Find(type, hash)) {
        if (BinaryToShader(shader, *entry)) {
            ++g_hits;
            return Result::Cached;
        }
        char hex[17];
        HashHex(hash, hex, 8);
        Log::Error("cached shader %s rejected by glShaderBinary", hex);
        ++g_failures;
        return Result::Failed;
    }

    if (!g_has_compiler) {
        ++g_misses;
        RecordMiss(type, hash, source);
        return Result::Missing;
    }

    glShaderSource(shader, 1, &source, nullptr);
    glCompileShader(shader);
    GLint status = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &status);
    if (!status) {
        ++g_failures;
        return Result::Failed;
    }
    ++g_compiled;

    if (g_get_binary) {
        std::vector<unsigned char> buffer(kMaxBinary);
        GLsizei length = 0;
        GLenum format = kBinaryFormat;
        g_get_binary(shader, (GLsizei)buffer.size(), &length, &format, buffer.data());
        if (length > 0 && Add(type, hash, buffer.data(), (size_t)length, true)) SaveUser();
    }
    return Result::Compiled;
}

inline bool Init() {
    Log::Section("SHADER CACHE");
    g_entries.clear();
    g_reported.clear();
    g_hits = g_compiled = g_misses = g_failures = 0;

    GLboolean compiler = GL_FALSE;
    glGetBooleanv(GL_SHADER_COMPILER, &compiler);
    g_has_compiler = compiler == GL_TRUE;
    g_get_binary = (GetShaderBinaryFn)Gpu::Symbol(Gpu::g_piglet, "glPigletGetShaderBinarySCE");
    Log::Value("runtime compiler", "%s", g_has_compiler ? "available" : "none");
    Log::Value("binary export", "%s", g_get_binary ? "glPigletGetShaderBinarySCE" : "none");

    LoadFile(kPackagePath, false);
    LoadFile(kUserPath, true);
    Log::Check("Shader cache", Log::Result::Ok, "%d entries, compiler %s",
               (int)g_entries.size(), g_has_compiler ? "on" : "off");
    return true;
}

inline void Report() {
    Log::Value("shader cache", "%d cached, %d compiled, %d missing, %d failed", g_hits,
               g_compiled, g_misses, g_failures);
}

}  // namespace ShaderCache
