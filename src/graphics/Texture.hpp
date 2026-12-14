#pragma once

#include "Gpu.hpp"

namespace Texture {

constexpr int kMaxSize = 4096;

enum class Filter { Nearest, Linear };
enum class Wrap { Clamp, Repeat };

struct Handle {
    GLuint id = 0;
    int width = 0;
    int height = 0;
    bool Valid() const { return id != 0; }
};

struct Target {
    GLuint fbo = 0;
    Handle texture;
    bool Valid() const { return fbo != 0 && texture.Valid(); }
};

inline int g_count = 0;
inline uint64_t g_bytes = 0;

inline void DrainErrors() {
    for (int i = 0; i < 8 && glGetError() != GL_NO_ERROR; ++i) {
    }
}

inline void SetParams(Filter filter, Wrap wrap) {
    const GLint min_mag = filter == Filter::Linear ? GL_LINEAR : GL_NEAREST;
    const GLint wrap_mode = wrap == Wrap::Repeat ? GL_REPEAT : GL_CLAMP_TO_EDGE;
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, min_mag);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, min_mag);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap_mode);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap_mode);
}

inline Handle Create(int width, int height, const unsigned char* rgba,
                     Filter filter = Filter::Linear, Wrap wrap = Wrap::Clamp) {
    Handle handle;
    if (width <= 0 || height <= 0 || width > kMaxSize || height > kMaxSize) {
        Log::Error("texture size %dx%d is out of range (max %d)", width, height, kMaxSize);
        return handle;
    }

    GLuint id = 0;
    glGenTextures(1, &id);
    glBindTexture(GL_TEXTURE_2D, id);
    SetParams(filter, wrap);
    DrainErrors();
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE,
                 rgba);
    if (Gpu::CheckErrors("texture create")) {
        glDeleteTextures(1, &id);
        return handle;
    }

    handle.id = id;
    handle.width = width;
    handle.height = height;
    ++g_count;
    g_bytes += (uint64_t)width * (uint64_t)height * 4ull;
    return handle;
}

inline Handle CreateSolid(unsigned char r, unsigned char g, unsigned char b,
                          unsigned char a = 255) {
    const unsigned char pixel[4] = {r, g, b, a};
    return Create(1, 1, pixel, Filter::Nearest, Wrap::Clamp);
}

inline bool Update(const Handle& texture, int x, int y, int width, int height,
                   const unsigned char* rgba) {
    if (!texture.Valid() || !rgba) return false;
    if (x < 0 || y < 0 || x + width > texture.width || y + height > texture.height) {
        Log::Error("texture update %d,%d %dx%d outside %dx%d", x, y, width, height,
                   texture.width, texture.height);
        return false;
    }
    glBindTexture(GL_TEXTURE_2D, texture.id);
    DrainErrors();
    glTexSubImage2D(GL_TEXTURE_2D, 0, x, y, width, height, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    return Gpu::CheckErrors("texture update") == 0;
}

inline void Bind(const Handle& texture, int unit = 0) {
    glActiveTexture(GL_TEXTURE0 + unit);
    glBindTexture(GL_TEXTURE_2D, texture.id);
}

inline void Destroy(Handle& texture) {
    if (!texture.Valid()) return;
    glDeleteTextures(1, &texture.id);
    --g_count;
    g_bytes -= (uint64_t)texture.width * (uint64_t)texture.height * 4ull;
    texture = Handle();
}

inline Target CreateTarget(int width, int height) {
    Target target;
    target.texture = Create(width, height, nullptr, Filter::Linear, Wrap::Clamp);
    if (!target.texture.Valid()) return Target();

    glGenFramebuffers(1, &target.fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, target.fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
                           target.texture.id, 0);
    const GLenum status = glCheckFramebufferStatus(GL_FRAMEBUFFER);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (status != GL_FRAMEBUFFER_COMPLETE) {
        Log::Error("render target %dx%d incomplete: 0x%04X", width, height, status);
        glDeleteFramebuffers(1, &target.fbo);
        Destroy(target.texture);
        return Target();
    }
    return target;
}

inline void BindTarget(const Target& target) {
    glBindFramebuffer(GL_FRAMEBUFFER, target.fbo);
    glViewport(0, 0, target.texture.width, target.texture.height);
}

inline void BindScreen() {
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, Gpu::kWidth, Gpu::kHeight);
}

inline void DestroyTarget(Target& target) {
    if (target.fbo) glDeleteFramebuffers(1, &target.fbo);
    Destroy(target.texture);
    target = Target();
}

inline void ReadPixel(int x, int y, unsigned char* rgba) {
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
}

}  // namespace Texture