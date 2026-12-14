#pragma once

#include "Gpu.hpp"

namespace Shaders {

constexpr GLenum kBinaryFormat = 0;

struct Blob {
    char* ident;
    unsigned char hash[16];
    uint64_t len;
    unsigned char* code;
};

struct Texmap {
    GLuint program = 0;
    GLint a_vertex = -1;
    GLint u_modelView = -1;
    GLint u_projection = -1;
    GLint u_textureSpace = -1;
    GLint u_color = -1;
    GLint u_opacity = -1;
    GLint s_sampler = -1;
    bool Valid() const { return program != 0; }
};

inline Blob* g_entries = nullptr;
inline int g_count = 0;
inline Texmap g_solid;
inline Texmap g_textured;
inline Texmap g_plain;

inline void Identity(float* m) {
    memset(m, 0, 16 * sizeof(float));
    m[0] = m[5] = m[10] = m[15] = 1.0f;
}

inline void Ortho(float* m, float width, float height) {
    memset(m, 0, 16 * sizeof(float));
    m[0] = 2.0f / width;
    m[5] = -2.0f / height;
    m[10] = -1.0f;
    m[12] = -1.0f;
    m[13] = 1.0f;
    m[15] = 1.0f;
}

inline bool LoadTable() {
    void* address = Gpu::Symbol(Gpu::g_precompiled, "scePrecompiledShaderEntries");
    if (!address) {
        Log::Check("Shader table", Log::Result::Fail, "scePrecompiledShaderEntries not found");
        return false;
    }
    g_entries = (Blob*)address;
    g_count = 0;
    for (Blob* e = g_entries; e->ident && g_count < 2000; ++e) ++g_count;
    Log::Value("shader table", "%d precompiled shaders", g_count);
    return g_count > 0;
}

inline const Blob* Find(const char* name) {
    if (!g_entries) return nullptr;
    int index = 0;
    for (Blob* e = g_entries; e->ident && index < 2000; ++e, ++index) {
        if (strcmp(e->ident, name) == 0) return e;
    }
    return nullptr;
}

inline void DrainErrors() {
    for (int i = 0; i < 8 && glGetError() != GL_NO_ERROR; ++i) {
    }
}

inline GLuint Link(const char* vertex_name, const char* fragment_name) {
    const Blob* vertex = Find(vertex_name);
    const Blob* fragment = Find(fragment_name);
    if (!vertex || !fragment) {
        Log::Error("shader not found: %s / %s", vertex_name, fragment_name);
        return 0;
    }

    GLuint vs = glCreateShader(GL_VERTEX_SHADER);
    GLuint fs = glCreateShader(GL_FRAGMENT_SHADER);
    GLuint program = glCreateProgram();

    DrainErrors();
    glShaderBinary(1, &vs, kBinaryFormat, vertex->code, (GLsizei)vertex->len);
    const GLenum vs_error = glGetError();
    glShaderBinary(1, &fs, kBinaryFormat, fragment->code, (GLsizei)fragment->len);
    const GLenum fs_error = glGetError();

    glAttachShader(program, vs);
    glAttachShader(program, fs);
    glLinkProgram(program);
    GLint linked = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &linked);

    glDeleteShader(vs);
    glDeleteShader(fs);

    if (vs_error || fs_error || !linked) {
        char info[256] = {0};
        glGetProgramInfoLog(program, sizeof(info) - 1, nullptr, info);
        Log::Error("link failed %s + %s (vs 0x%04X fs 0x%04X): %s", vertex_name,
                   fragment_name, vs_error, fs_error, info[0] ? info : "(empty)");
        glDeleteProgram(program);
        DrainErrors();
        return 0;
    }
    DrainErrors();
    return program;
}

inline bool BuildTexmap(Texmap& out, const char* label, const char* fragment_name,
                        bool needs_color, bool needs_opacity, bool needs_sampler) {
    out = Texmap();
    out.program = Link("texmap/v_2.vert", fragment_name);
    if (!out.program) {
        Log::Value(label, "failed");
        return false;
    }
    out.a_vertex = glGetAttribLocation(out.program, "a_vertex");
    out.u_modelView = glGetUniformLocation(out.program, "u_modelViewMatrix");
    out.u_projection = glGetUniformLocation(out.program, "u_projectionMatrix");
    out.u_textureSpace = glGetUniformLocation(out.program, "u_textureSpaceMatrix");
    out.u_color = glGetUniformLocation(out.program, "u_color");
    out.u_opacity = glGetUniformLocation(out.program, "u_opacity");
    out.s_sampler = glGetUniformLocation(out.program, "s_sampler");

    bool ok = out.a_vertex >= 0 && out.u_modelView >= 0 && out.u_projection >= 0 &&
              out.u_textureSpace >= 0;
    if (needs_color && out.u_color < 0) ok = false;
    if (needs_opacity && out.u_opacity < 0) ok = false;
    if (needs_sampler && out.s_sampler < 0) ok = false;

    Log::Value(label, "%s  program %u", ok ? "ok" : "missing locations", out.program);
    if (!ok) {
        glDeleteProgram(out.program);
        out = Texmap();
    }
    return ok;
}

inline bool Init() {
    Log::Section("SHADERS");
    if (!LoadTable()) return false;

    bool ok = true;
    ok = BuildTexmap(g_solid, "texmap solid", "texmap/f_0.frag", true, false, false) && ok;
    ok = BuildTexmap(g_textured, "texmap textured", "texmap/f_2.frag", false, true, true) && ok;
    ok = BuildTexmap(g_plain, "texmap plain", "texmap/f_1.frag", false, false, true) && ok;

    Log::Check("Shaders", ok ? Log::Result::Ok : Log::Result::Fail,
               "%d precompiled, texmap solid/textured/plain %s", g_count,
               ok ? "linked" : "incomplete");
    return ok;
}

inline void Shutdown() {
    Texmap* programs[] = {&g_solid, &g_textured, &g_plain};
    for (Texmap* p : programs) {
        if (p->program) glDeleteProgram(p->program);
        *p = Texmap();
    }
}

}  // namespace Shaders