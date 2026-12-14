#include "Log.hpp"

#include "graphics/Gpu.hpp"
#include "graphics/Shaders.hpp"
#include "graphics/SpriteBatch.hpp"
#include "graphics/Texture.hpp"

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

namespace {

constexpr const char* kLogPath = "/data/FridayNative/funkingame.log";
constexpr int kTestSeconds = 15;
constexpr int kSpriteCols = 50;
constexpr int kSpriteRows = 40;
constexpr int kTargetSize = 256;
constexpr int kAtlasW = 128;
constexpr int kAtlasH = 64;

struct Scene {
    Texture::Handle atlas;
    Texture::Handle blue;
    Texture::Target target;
};

bool Near(int value, int expected, int tolerance) {
    const int diff = value - expected;
    return diff <= tolerance && diff >= -tolerance;
}

bool PixelIs(const unsigned char* px, int r, int g, int b, int tolerance) {
    return Near(px[0], r, tolerance) && Near(px[1], g, tolerance) &&
           Near(px[2], b, tolerance);
}

void BuildAtlas(unsigned char* out) {
    for (int y = 0; y < kAtlasH; ++y) {
        for (int x = 0; x < kAtlasW; ++x) {
            unsigned char* p = out + (y * kAtlasW + x) * 4;
            if (x < 64) {
                const bool light = (((x / 8) + (y / 8)) % 2) == 0;
                p[0] = light ? 235 : 40;
                p[1] = light ? 235 : 90;
                p[2] = light ? 235 : 200;
                p[3] = 255;
            } else {
                const float dx = (float)(x - 64) + 0.5f - 32.0f;
                const float dy = (float)y + 0.5f - 32.0f;
                const float d = sqrtf(dx * dx + dy * dy) / 32.0f;
                float a = d >= 1.0f ? 0.0f : 1.0f - d;
                a = a * a * (3.0f - 2.0f * a);
                p[0] = 255;
                p[1] = 170;
                p[2] = 60;
                p[3] = (unsigned char)(a * 255.0f + 0.5f);
            }
        }
    }
    Pixels::Premultiply(out, (size_t)kAtlasW * kAtlasH);
}

bool CreateScene(Scene& scene) {
    Log::Section("RESOURCES");
    static unsigned char atlas[kAtlasW * kAtlasH * 4];
    BuildAtlas(atlas);

    scene.atlas = Texture::Create(kAtlasW, kAtlasH, atlas);
    scene.blue = Texture::CreateSolid(0, 0, 255);
    scene.target = Texture::CreateTarget(kTargetSize, kTargetSize);

    const bool ok = scene.atlas.Valid() && scene.blue.Valid() && scene.target.Valid();
    Log::Check("Resources", ok ? Log::Result::Ok : Log::Result::Fail,
               "%d textures, %.1f KB, render target %dx%d %s", Texture::g_count,
               (double)Texture::g_bytes / 1024.0, kTargetSize, kTargetSize,
               scene.target.Valid() ? "complete" : "failed");
    return ok;
}

void DestroyScene(Scene& scene) {
    Texture::DestroyTarget(scene.target);
    Texture::Destroy(scene.blue);
    Texture::Destroy(scene.atlas);
}

void DrawTargetPass(const Scene& scene, double t, bool verify) {
    Texture::BindTarget(scene.target);
    Gpu::Clear(0.08f, 0.10f, 0.35f);

    SpriteBatch::Begin((float)kTargetSize, (float)kTargetSize, true);
    SpriteBatch::DrawRect(16.0f, 16.0f, 96.0f, 64.0f, 1.0f, 0.0f, 0.0f, 1.0f);

    SpriteBatch::Sprite sprite;
    sprite.src_x = 0.0f;
    sprite.src_w = 64.0f;
    sprite.src_h = 64.0f;
    sprite.x = (float)kTargetSize * 0.5f;
    sprite.y = 160.0f;
    sprite.origin_x = 32.0f;
    sprite.origin_y = 32.0f;
    sprite.scale_x = 2.0f;
    sprite.scale_y = 2.0f;
    sprite.rotation = (float)t;
    SpriteBatch::DrawSprite(scene.atlas, sprite);
    SpriteBatch::End();

    if (verify) {
        unsigned char direct[4] = {0, 0, 0, 0};
        unsigned char flipped[4] = {0, 0, 0, 0};
        Texture::ReadPixel(30, 30, direct);
        Texture::ReadPixel(30, kTargetSize - 1 - 30, flipped);
        if (PixelIs(direct, 255, 0, 0, 4)) {
            Log::Check("Render target", Log::Result::Ok, "drawn and read back, orientation correct");
        } else if (PixelIs(flipped, 255, 0, 0, 4)) {
            Log::Check("Render target", Log::Result::Warn, "content is flipped vertically");
        } else {
            Log::Check("Render target", Log::Result::Fail,
                       "pixel %d %d %d %d, expected red", direct[0], direct[1], direct[2],
                       direct[3]);
        }
    }
    Texture::BindScreen();
}

void DrawScreen(const Scene& scene, double t) {
    using SpriteBatch::Blend;

    SpriteBatch::DrawRect(20.0f, 20.0f, 100.0f, 100.0f, 1.0f, 0.0f, 0.0f, 1.0f);
    SpriteBatch::DrawRect(70.0f, 20.0f, 100.0f, 100.0f, 0.0f, 0.0f, 1.0f, 0.5f);
    SpriteBatch::DrawRect(20.0f, 140.0f, 100.0f, 100.0f, 1.0f, 0.0f, 0.0f, 1.0f);
    SpriteBatch::DrawTexture(scene.blue, 70.0f, 140.0f, 100.0f, 100.0f, 0.5f);

    const float progress = (float)(t / kTestSeconds);
    SpriteBatch::DrawRect(240.0f, 48.0f, 1600.0f * progress, 8.0f, 0.2f, 0.8f, 0.3f, 1.0f);

    for (int i = 0; i < kSpriteCols * kSpriteRows; ++i) {
        const int col = i % kSpriteCols;
        const int row = i / kSpriteCols;
        SpriteBatch::Sprite sprite;
        sprite.src_x = (i & 1) ? 64.0f : 0.0f;
        sprite.src_w = 64.0f;
        sprite.src_h = 64.0f;
        sprite.x = 240.0f + (float)col * 32.0f + 16.0f;
        sprite.y = 80.0f + (float)row * 24.0f + 12.0f;
        sprite.origin_x = 32.0f;
        sprite.origin_y = 32.0f;
        const float scale = 0.30f + 0.08f * sinf((float)t * 2.0f + (float)i * 0.05f);
        sprite.scale_x = scale;
        sprite.scale_y = scale;
        sprite.rotation = (float)t + (float)i * 0.1f;
        SpriteBatch::DrawSprite(scene.atlas, sprite);
    }

    for (int i = 0; i < 24; ++i) {
        const float angle = (float)t * 0.7f + (float)i * 0.2618f;
        SpriteBatch::Sprite sprite;
        sprite.src_x = 64.0f;
        sprite.src_w = 64.0f;
        sprite.src_h = 64.0f;
        sprite.x = 1040.0f + cosf(angle) * 500.0f;
        sprite.y = 560.0f + sinf(angle) * 380.0f;
        sprite.origin_x = 32.0f;
        sprite.origin_y = 32.0f;
        sprite.scale_x = 3.0f;
        sprite.scale_y = 3.0f;
        sprite.opacity = 0.6f;
        sprite.blend = Blend::Additive;
        SpriteBatch::DrawSprite(scene.atlas, sprite);
    }

    for (int i = 0; i < 100; ++i) {
        SpriteBatch::Sprite sprite;
        sprite.src_x = 0.0f;
        sprite.src_w = 64.0f;
        sprite.src_h = 64.0f;
        sprite.x = 252.0f + (float)i * 16.0f;
        sprite.y = 1056.0f;
        sprite.origin_x = 32.0f;
        sprite.origin_y = 32.0f;
        sprite.scale_x = 0.4f;
        sprite.scale_y = 0.4f;
        sprite.rotation = -(float)t + (float)i * 0.2f;
        sprite.opacity = 0.5f;
        SpriteBatch::DrawSprite(scene.atlas, sprite);
    }

    SpriteBatch::DrawTexture(scene.target.texture, 20.0f, 280.0f, (float)kTargetSize,
                             (float)kTargetSize);
    SpriteBatch::DrawRect(18.0f, 278.0f, 260.0f, 2.0f, 1.0f, 1.0f, 1.0f, 1.0f);
    SpriteBatch::DrawRect(18.0f, 536.0f, 260.0f, 2.0f, 1.0f, 1.0f, 1.0f, 1.0f);
    SpriteBatch::DrawRect(18.0f, 278.0f, 2.0f, 260.0f, 1.0f, 1.0f, 1.0f, 1.0f);
    SpriteBatch::DrawRect(276.0f, 278.0f, 2.0f, 260.0f, 1.0f, 1.0f, 1.0f, 1.0f);
}

void VerifyBlend() {
    unsigned char solid[4] = {0, 0, 0, 0};
    unsigned char textured[4] = {0, 0, 0, 0};
    Texture::ReadPixel(95, Gpu::kHeight - 1 - 70, solid);
    Texture::ReadPixel(95, Gpu::kHeight - 1 - 190, textured);

    Log::Check("Blend solid", PixelIs(solid, 128, 0, 128, 8) ? Log::Result::Ok : Log::Result::Fail,
               "pixel %d %d %d (expected ~128 0 128)", solid[0], solid[1], solid[2]);
    Log::Check("Blend texture",
               PixelIs(textured, 128, 0, 128, 8) ? Log::Result::Ok : Log::Result::Fail,
               "pixel %d %d %d (expected ~128 0 128)", textured[0], textured[1], textured[2]);
}

void RunTest(const Scene& scene) {
    Log::Section("FRAME LOOP");
    Log::Info("drawing %d s: %d sprites, glows, opacity, render target", kTestSeconds,
              kSpriteCols * kSpriteRows);

    const uint64_t start_us = sceKernelGetProcessTime();
    uint64_t second_start_us = start_us;
    int frames_second = 0;
    int frame = 0;
    int min_fps = 1 << 30;
    int max_fps = 0;
    int gl_errors = 0;
    int last_calls = 0;
    int last_quads = 0;
    double work_sum_ms = 0.0;
    double work_max_ms = 0.0;
    bool present_failed = false;

    for (;;) {
        const uint64_t frame_start = sceKernelGetProcessTime();
        const double t = (double)(frame_start - start_us) / 1000000.0;
        if (t >= (double)kTestSeconds) break;

        DrawTargetPass(scene, t, frame == 2);

        Gpu::Clear(0.05f, 0.05f, 0.08f);
        SpriteBatch::Begin();
        DrawScreen(scene, t);
        SpriteBatch::End();
        last_calls = SpriteBatch::DrawCalls();
        last_quads = SpriteBatch::Quads();

        if (frame == 2) VerifyBlend();
        if (frame < 5) gl_errors += Gpu::CheckErrors("frame");

        const double work_ms = (double)(sceKernelGetProcessTime() - frame_start) / 1000.0;
        work_sum_ms += work_ms;
        if (work_ms > work_max_ms) work_max_ms = work_ms;

        if (!Gpu::Present()) {
            present_failed = true;
            break;
        }
        ++frame;
        ++frames_second;

        const uint64_t now = sceKernelGetProcessTime();
        if (now - second_start_us >= 1000000ull) {
            Log::Info("%2d s  %3d FPS  %2d draw calls  %5d quads", (int)t, frames_second,
                      last_calls, last_quads);
            if (frames_second < min_fps) min_fps = frames_second;
            if (frames_second > max_fps) max_fps = frames_second;
            frames_second = 0;
            second_start_us = now;
        }
    }

    const double seconds = (double)(sceKernelGetProcessTime() - start_us) / 1000000.0;
    const double average = seconds > 0.0 ? frame / seconds : 0.0;

    if (present_failed) {
        Log::Check("Frame loop", Log::Result::Fail, "eglSwapBuffers failed on frame %d", frame);
    } else {
        Log::Check("Frame loop", average >= 55.0 ? Log::Result::Ok : Log::Result::Warn,
                   "%d frames, average %.1f FPS (min %d, max %d)", frame, average,
                   min_fps == (1 << 30) ? 0 : min_fps, max_fps);
    }
    Log::Check("Sprite batch",
               (last_quads >= 2000 && last_calls <= 20) ? Log::Result::Ok : Log::Result::Warn,
               "%d quads in %d draw calls, work %.2f ms avg / %.2f ms max", last_quads,
               last_calls, frame > 0 ? work_sum_ms / frame : 0.0, work_max_ms);
    Log::Check("GL errors", gl_errors == 0 ? Log::Result::Ok : Log::Result::Fail,
               "%d errors in the first frames", gl_errors);
}

}  // namespace

int main() {
    Log::Init("graphics layer test (Gpu / Shaders / Texture / SpriteBatch)", kLogPath);

    if (!Gpu::Init()) Log::Fatal("GPU initialization failed");
    if (!Shaders::Init()) Log::Fatal("shader initialization failed");
    if (!SpriteBatch::Init()) Log::Fatal("sprite batch initialization failed");

    Scene scene;
    if (!CreateScene(scene)) Log::Fatal("resource creation failed");

    RunTest(scene);

    Log::Section("SHUTDOWN");
    DestroyScene(scene);
    SpriteBatch::Shutdown();
    Shaders::Shutdown();
    Gpu::Shutdown();
    Log::Close();

    sceSystemServiceLoadExec("exit", NULL);
    for (;;) sceKernelUsleep(1000000);
    return 0;
}