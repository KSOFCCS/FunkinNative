#pragma once

#include "Gpu.hpp"
#include "Shaders.hpp"
#include "Texture.hpp"

#include <math.h>
#include <stddef.h>

namespace Pixels {

inline void Premultiply(unsigned char* rgba, size_t pixel_count) {
    for (size_t i = 0; i < pixel_count; ++i) {
        unsigned char* p = rgba + i * 4;
        const unsigned alpha = p[3];
        p[0] = (unsigned char)((p[0] * alpha + 127) / 255);
        p[1] = (unsigned char)((p[1] * alpha + 127) / 255);
        p[2] = (unsigned char)((p[2] * alpha + 127) / 255);
    }
}

}  // namespace Pixels

namespace SpriteBatch {

constexpr int kMaxQuads = 10000;
constexpr int kFloatsPerVertex = 4;

enum class Blend { Alpha, Additive, Multiply, Opaque };

struct Sprite {
    float src_x = 0.0f;
    float src_y = 0.0f;
    float src_w = 0.0f;
    float src_h = 0.0f;
    float x = 0.0f;
    float y = 0.0f;
    float scale_x = 1.0f;
    float scale_y = 1.0f;
    float rotation = 0.0f;
    float origin_x = 0.0f;
    float origin_y = 0.0f;
    float opacity = 1.0f;
    bool flip_x = false;
    bool flip_y = false;
    Blend blend = Blend::Alpha;
};

struct Key {
    bool solid = false;
    GLuint texture = 0;
    float a = 0.0f;
    float b = 0.0f;
    float c = 0.0f;
    float d = 0.0f;
    Blend blend = Blend::Alpha;
};

inline GLuint g_vbo = 0;
inline float g_vertices[kMaxQuads * 6 * kFloatsPerVertex];
inline int g_vertex_count = 0;
inline Key g_key;
inline float g_projection[16];
inline float g_identity[16];
inline int g_draw_calls = 0;
inline int g_quads = 0;
inline bool g_active = false;

inline bool SameKey(const Key& l, const Key& r) {
    return l.solid == r.solid && l.texture == r.texture && l.a == r.a && l.b == r.b &&
           l.c == r.c && l.d == r.d && l.blend == r.blend;
}

inline void ApplyBlend(Blend blend) {
    if (blend == Blend::Opaque) {
        glDisable(GL_BLEND);
        return;
    }
    glEnable(GL_BLEND);
    switch (blend) {
        case Blend::Additive: glBlendFunc(GL_ONE, GL_ONE); break;
        case Blend::Multiply: glBlendFunc(GL_DST_COLOR, GL_ONE_MINUS_SRC_ALPHA); break;
        default: glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA); break;
    }
}

inline void Flush() {
    if (g_vertex_count == 0) return;

    const Shaders::Texmap& program = g_key.solid ? Shaders::g_solid : Shaders::g_textured;
    if (!program.Valid()) {
        g_vertex_count = 0;
        return;
    }

    glUseProgram(program.program);
    glUniformMatrix4fv(program.u_projection, 1, GL_FALSE, g_projection);
    glUniformMatrix4fv(program.u_modelView, 1, GL_FALSE, g_identity);
    glUniformMatrix4fv(program.u_textureSpace, 1, GL_FALSE, g_identity);
    if (g_key.solid) {
        glUniform4f(program.u_color, g_key.a, g_key.b, g_key.c, g_key.d);
    } else {
        glUniform1f(program.u_opacity, g_key.d);
        glUniform1i(program.s_sampler, 0);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, g_key.texture);
    }
    ApplyBlend(g_key.blend);

    glBindBuffer(GL_ARRAY_BUFFER, g_vbo);
    glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)(g_vertex_count * kFloatsPerVertex * sizeof(float)),
                 g_vertices, GL_STREAM_DRAW);
    glEnableVertexAttribArray(program.a_vertex);
    glVertexAttribPointer(program.a_vertex, 4, GL_FLOAT, GL_FALSE, 0, nullptr);
    glDrawArrays(GL_TRIANGLES, 0, g_vertex_count);
    glDisableVertexAttribArray(program.a_vertex);
    glBindBuffer(GL_ARRAY_BUFFER, 0);

    ++g_draw_calls;
    g_vertex_count = 0;
}

inline void Push(const Key& key, const float* xy, float u0, float v0, float u1, float v1) {
    if (!g_active) return;
    if (g_vertex_count > 0 &&
        (!SameKey(key, g_key) || g_vertex_count + 6 > kMaxQuads * 6)) {
        Flush();
    }
    g_key = key;

    const float tl[4] = {xy[0], xy[1], u0, v0};
    const float tr[4] = {xy[2], xy[3], u1, v0};
    const float br[4] = {xy[4], xy[5], u1, v1};
    const float bl[4] = {xy[6], xy[7], u0, v1};
    const float* order[6] = {tl, tr, br, tl, br, bl};

    float* out = g_vertices + g_vertex_count * kFloatsPerVertex;
    for (int i = 0; i < 6; ++i) {
        memcpy(out, order[i], 4 * sizeof(float));
        out += 4;
    }
    g_vertex_count += 6;
    ++g_quads;
}

inline bool Init() {
    glGenBuffers(1, &g_vbo);
    if (!g_vbo) {
        Log::Check("Sprite batch", Log::Result::Fail, "could not create the vertex buffer");
        return false;
    }
    if (!Shaders::g_solid.Valid() || !Shaders::g_textured.Valid()) {
        Log::Check("Sprite batch", Log::Result::Fail, "texmap programs are not ready");
        return false;
    }
    Log::Check("Sprite batch", Log::Result::Ok, "ready, up to %d quads per draw call",
               kMaxQuads);
    return true;
}

inline void Shutdown() {
    if (g_vbo) glDeleteBuffers(1, &g_vbo);
    g_vbo = 0;
}

inline void Begin(float width = (float)Gpu::kWidth, float height = (float)Gpu::kHeight,
                  bool to_texture = false) {
    Shaders::Ortho(g_projection, width, height);
    if (to_texture) {
        g_projection[5] = 2.0f / height;
        g_projection[13] = -1.0f;
    }
    Shaders::Identity(g_identity);
    glDisable(GL_CULL_FACE);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_SCISSOR_TEST);
    g_vertex_count = 0;
    g_draw_calls = 0;
    g_quads = 0;
    g_active = true;
}

inline void End() {
    Flush();
    g_active = false;
}

inline int DrawCalls() { return g_draw_calls; }
inline int Quads() { return g_quads; }

inline void DrawQuad(const Texture::Handle& texture, const float* xy, float u0, float v0,
                     float u1, float v1, float opacity = 1.0f, Blend blend = Blend::Alpha) {
    if (!texture.Valid()) return;
    Key key;
    key.texture = texture.id;
    key.d = opacity;
    key.blend = blend;
    Push(key, xy, u0, v0, u1, v1);
}

inline void DrawSolidQuad(const float* xy, float r, float g, float b, float a,
                          Blend blend = Blend::Alpha) {
    Key key;
    key.solid = true;
    key.a = r * a;
    key.b = g * a;
    key.c = b * a;
    key.d = a;
    key.blend = blend;
    Push(key, xy, 0.0f, 0.0f, 1.0f, 1.0f);
}

inline void DrawRect(float x, float y, float w, float h, float r, float g, float b,
                     float a = 1.0f, Blend blend = Blend::Alpha) {
    const float xy[8] = {x, y, x + w, y, x + w, y + h, x, y + h};
    DrawSolidQuad(xy, r, g, b, a, blend);
}

inline void DrawTexture(const Texture::Handle& texture, float x, float y, float w, float h,
                        float opacity = 1.0f, Blend blend = Blend::Alpha) {
    const float xy[8] = {x, y, x + w, y, x + w, y + h, x, y + h};
    DrawQuad(texture, xy, 0.0f, 0.0f, 1.0f, 1.0f, opacity, blend);
}

inline void DrawSprite(const Texture::Handle& texture, const Sprite& sprite) {
    if (!texture.Valid()) return;

    const float width = (float)texture.width;
    const float height = (float)texture.height;
    const float sw = sprite.src_w > 0.0f ? sprite.src_w : width;
    const float sh = sprite.src_h > 0.0f ? sprite.src_h : height;

    float u0 = sprite.src_x / width;
    float v0 = sprite.src_y / height;
    float u1 = (sprite.src_x + sw) / width;
    float v1 = (sprite.src_y + sh) / height;
    if (sprite.flip_x) {
        const float t = u0;
        u0 = u1;
        u1 = t;
    }
    if (sprite.flip_y) {
        const float t = v0;
        v0 = v1;
        v1 = t;
    }

    const float cs = sprite.rotation != 0.0f ? cosf(sprite.rotation) : 1.0f;
    const float sn = sprite.rotation != 0.0f ? sinf(sprite.rotation) : 0.0f;
    const float lx[4] = {0.0f, sw, sw, 0.0f};
    const float ly[4] = {0.0f, 0.0f, sh, sh};

    float xy[8];
    for (int i = 0; i < 4; ++i) {
        const float px = (lx[i] - sprite.origin_x) * sprite.scale_x;
        const float py = (ly[i] - sprite.origin_y) * sprite.scale_y;
        xy[i * 2] = sprite.x + px * cs - py * sn;
        xy[i * 2 + 1] = sprite.y + px * sn + py * cs;
    }
    DrawQuad(texture, xy, u0, v0, u1, v1, sprite.opacity, sprite.blend);
}

}  // namespace SpriteBatch