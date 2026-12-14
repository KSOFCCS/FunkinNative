#pragma once

#include "Log.hpp"

#include <orbis/libkernel.h>
#include <orbis/SystemService.h>
#include <orbis/Pigletv2VSH.h>

#include <EGL/egl.h>
#include <GLES2/gl2.h>

#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern "C" int FunkinDlsym(int handle, const char* symbol, void** address)
    __asm__("sceKernelDlsym");

namespace Gpu {

constexpr int kWidth = 1920;
constexpr int kHeight = 1080;
constexpr uint64_t kFrameUs = 16667;

constexpr uint32_t kSystemSharedMemory = 0x200000;
constexpr uint32_t kVideoSharedMemory = 0x2400000;
constexpr uint32_t kMaxMappedFlexible = 0xAA00000;
constexpr uint32_t kDrawCommandBuffer = 0xC0000;
constexpr uint32_t kLcueResourceBuffer = 0x10000;

inline const char* g_sandbox = nullptr;
inline int g_piglet = -1;
inline int g_precompiled = -1;
inline EGLDisplay g_display = EGL_NO_DISPLAY;
inline EGLSurface g_surface = EGL_NO_SURFACE;
inline EGLContext g_context = EGL_NO_CONTEXT;
inline uint64_t g_last_present_us = 0;
inline uint64_t g_frames = 0;

inline const char* EglErrorName(EGLint error) {
    switch (error) {
        case EGL_SUCCESS: return "EGL_SUCCESS";
        case EGL_NOT_INITIALIZED: return "EGL_NOT_INITIALIZED";
        case EGL_BAD_ACCESS: return "EGL_BAD_ACCESS";
        case EGL_BAD_ALLOC: return "EGL_BAD_ALLOC";
        case EGL_BAD_ATTRIBUTE: return "EGL_BAD_ATTRIBUTE";
        case EGL_BAD_CONFIG: return "EGL_BAD_CONFIG";
        case EGL_BAD_CONTEXT: return "EGL_BAD_CONTEXT";
        case EGL_BAD_CURRENT_SURFACE: return "EGL_BAD_CURRENT_SURFACE";
        case EGL_BAD_DISPLAY: return "EGL_BAD_DISPLAY";
        case EGL_BAD_MATCH: return "EGL_BAD_MATCH";
        case EGL_BAD_NATIVE_PIXMAP: return "EGL_BAD_NATIVE_PIXMAP";
        case EGL_BAD_NATIVE_WINDOW: return "EGL_BAD_NATIVE_WINDOW";
        case EGL_BAD_PARAMETER: return "EGL_BAD_PARAMETER";
        case EGL_BAD_SURFACE: return "EGL_BAD_SURFACE";
        case EGL_CONTEXT_LOST: return "EGL_CONTEXT_LOST";
        default: return "unknown";
    }
}

inline const char* GlErrorName(GLenum error) {
    switch (error) {
        case GL_NO_ERROR: return "GL_NO_ERROR";
        case GL_INVALID_ENUM: return "GL_INVALID_ENUM";
        case GL_INVALID_VALUE: return "GL_INVALID_VALUE";
        case GL_INVALID_OPERATION: return "GL_INVALID_OPERATION";
        case GL_INVALID_FRAMEBUFFER_OPERATION: return "GL_INVALID_FRAMEBUFFER_OPERATION";
        case GL_OUT_OF_MEMORY: return "GL_OUT_OF_MEMORY";
        default: return "unknown";
    }
}

inline int CheckErrors(const char* where) {
    int count = 0;
    for (int i = 0; i < 8; ++i) {
        const GLenum error = glGetError();
        if (error == GL_NO_ERROR) break;
        Log::Error("%s: glGetError 0x%04X %s", where, error, GlErrorName(error));
        ++count;
    }
    return count;
}

inline int LoadSystemModule(const char* name, const char* label) {
    char path[256] = {0};
    int start_result = 0;
    if (g_sandbox && g_sandbox[0]) {
        snprintf(path, sizeof(path), "/%s/common/lib/%s", g_sandbox, name);
    } else {
        snprintf(path, sizeof(path), "/system/common/lib/%s", name);
    }
    const int handle = sceKernelLoadStartModule(path, 0, NULL, 0, NULL, &start_result);
    if (handle >= 0) {
        Log::Value(label, "handle %d  %s", handle, path);
    } else {
        Log::Value(label, "not found (0x%08X)", handle);
    }
    return handle;
}

inline void* Symbol(int handle, const char* name) {
    if (handle < 0) return nullptr;
    void* address = nullptr;
    if (FunkinDlsym(handle, name, &address) != 0) return nullptr;
    return address;
}

inline void HideSplashScreen() {
    const int handle = LoadSystemModule("libSceSystemService.sprx", "system service");
    void* address = Symbol(handle, "sceSystemServiceHideSplashScreen");
    if (!address) {
        Log::Check("Splash screen", Log::Result::Warn, "HideSplashScreen not found");
        return;
    }
    const int result = reinterpret_cast<int (*)()>(address)();
    Log::Check("Splash screen", result == 0 ? Log::Result::Ok : Log::Result::Warn,
               "sceSystemServiceHideSplashScreen returned 0x%08X", result);
}

inline bool ConfigurePiglet() {
    OrbisPglConfig cfg;
    memset(&cfg, 0, sizeof(cfg));
    cfg.size = sizeof(OrbisPglConfig);
    cfg.flags = ORBIS_PGL_FLAGS_USE_COMPOSITE_EXT |
                ORBIS_PGL_FLAGS_USE_FLEXIBLE_MEMORY | 0x60;
    cfg.processOrder = 1;
    cfg.systemSharedMemorySize = kSystemSharedMemory;
    cfg.videoSharedMemorySize = kVideoSharedMemory;
    cfg.maxMappedFlexibleMemory = kMaxMappedFlexible;
    cfg.drawCommandBufferSize = kDrawCommandBuffer;
    cfg.lcueResourceBufferSize = kLcueResourceBuffer;
    cfg.dbgPosCmd_0x40 = kWidth;
    cfg.dbgPosCmd_0x44 = kHeight;
    cfg.dbgPosCmd_0x48 = 0;
    cfg.dbgPosCmd_0x4C = 0;
    cfg.unk_0x5C = 2;

    if (!scePigletSetConfigurationVSH(&cfg)) {
        Log::Check("Piglet config", Log::Result::Fail, "configuration rejected");
        return false;
    }
    Log::Check("Piglet config", Log::Result::Ok, "accepted");
    return true;
}

inline bool EglFail(const char* call) {
    const EGLint error = eglGetError();
    Log::Check("EGL", Log::Result::Fail, "%s failed: 0x%04X %s", call, error,
               EglErrorName(error));
    return false;
}

inline bool CreateEgl() {
    g_display = EGL_NO_DISPLAY;
    for (int attempt = 1; attempt <= 5 && g_display == EGL_NO_DISPLAY; ++attempt) {
        g_display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (g_display == EGL_NO_DISPLAY) sceKernelUsleep(500000);
    }
    if (g_display == EGL_NO_DISPLAY) return EglFail("eglGetDisplay");

    EGLint major = 0, minor = 0;
    if (!eglInitialize(g_display, &major, &minor)) return EglFail("eglInitialize");
    if (!eglBindAPI(EGL_OPENGL_ES_API)) return EglFail("eglBindAPI");
    if (!eglSwapInterval(g_display, 0)) return EglFail("eglSwapInterval");

    const EGLint config_attribs[] = {
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 0, EGL_STENCIL_SIZE, 0, EGL_SAMPLE_BUFFERS, 0, EGL_SAMPLES, 0,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_NONE};
    EGLConfig config;
    EGLint num_configs = 0;
    if (!eglChooseConfig(g_display, config_attribs, &config, 1, &num_configs) ||
        num_configs < 1) {
        return EglFail("eglChooseConfig");
    }

    OrbisPglWindow window = {0, kWidth, kHeight};
    const EGLint surface_attribs[] = {EGL_RENDER_BUFFER, EGL_BACK_BUFFER, EGL_NONE};
    g_surface = eglCreateWindowSurface(g_display, config, &window, surface_attribs);
    if (g_surface == EGL_NO_SURFACE) return EglFail("eglCreateWindowSurface");

    const EGLint context_attribs[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    g_context = eglCreateContext(g_display, config, EGL_NO_CONTEXT, context_attribs);
    if (g_context == EGL_NO_CONTEXT) return EglFail("eglCreateContext");

    if (!eglMakeCurrent(g_display, g_surface, g_surface, g_context)) {
        return EglFail("eglMakeCurrent");
    }
    Log::Check("EGL", Log::Result::Ok, "EGL %d.%d, %dx%d, context current", major, minor,
               kWidth, kHeight);
    return true;
}

inline bool Init() {
    Log::Section("GPU");
    g_sandbox = sceKernelGetFsSandboxRandomWord();
    Log::Value("sandbox", "%s", (g_sandbox && g_sandbox[0]) ? g_sandbox : "(none)");

    g_piglet = LoadSystemModule("libScePigletv2VSH.sprx", "Piglet (OpenGL ES)");
    if (g_piglet < 0) {
        Log::Check("Piglet module", Log::Result::Fail, "libScePigletv2VSH.sprx not found");
        return false;
    }
    Log::Check("Piglet module", Log::Result::Ok, "loaded");

    g_precompiled = LoadSystemModule("libScePrecompiledShaders.sprx", "precompiled shaders");
    HideSplashScreen();

    if (!ConfigurePiglet()) return false;
    if (!CreateEgl()) return false;

    glViewport(0, 0, kWidth, kHeight);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_SCISSOR_TEST);
    g_last_present_us = sceKernelGetProcessTime();
    return true;
}

inline void Clear(float r, float g, float b, float a = 1.0f) {
    glClearColor(r, g, b, a);
    glClear(GL_COLOR_BUFFER_BIT);
}

inline bool Present() {
    if (!eglSwapBuffers(g_display, g_surface)) {
        const EGLint error = eglGetError();
        Log::Error("eglSwapBuffers failed on frame %llu: 0x%04X %s",
                   (unsigned long long)g_frames, error, EglErrorName(error));
        return false;
    }
    ++g_frames;

    const uint64_t elapsed = sceKernelGetProcessTime() - g_last_present_us;
    if (elapsed < kFrameUs) sceKernelUsleep((unsigned)(kFrameUs - elapsed));
    g_last_present_us = sceKernelGetProcessTime();
    return true;
}

inline uint64_t Frames() { return g_frames; }

inline void Shutdown() {
    if (g_display == EGL_NO_DISPLAY) return;
    eglMakeCurrent(g_display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (g_context != EGL_NO_CONTEXT) eglDestroyContext(g_display, g_context);
    if (g_surface != EGL_NO_SURFACE) eglDestroySurface(g_display, g_surface);
    eglTerminate(g_display);
    g_context = EGL_NO_CONTEXT;
    g_surface = EGL_NO_SURFACE;
    g_display = EGL_NO_DISPLAY;
    Log::Info("EGL released");
}

}  // namespace Gpu