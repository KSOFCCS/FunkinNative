#include "OrbisApplication.h"
#include "OrbisGpu.h"
#include "OrbisInput.h"
#include "OrbisLog.h"
#include "OrbisShaders.h"

#ifdef LIME_OPENAL // orbis:openal-prims-decl
extern "C" int lime_openal_register_prims();
#endif

#include <orbis/libkernel.h>
#include <orbis/SystemService.h>

#include <atomic>
#include <pthread.h>

namespace lime
{

	namespace orbis
	{
		static std::atomic<const char *> g_stage("startup");
		static std::atomic<uint64_t> g_frames(0);
		static std::atomic<bool> g_watchdogRunning(false);

		void MarkStage(const char *stage)
		{
			g_stage.store(stage, std::memory_order_relaxed);
		}

		static void *WatchdogMain(void *)
		{
			uint64_t lastFrames = g_frames.load();
			uint64_t lastChange = sceKernelGetProcessTime();
			uint64_t lastReport = 0;
			bool stalled = false;

			while (g_watchdogRunning.load())
			{
				sceKernelUsleep(250000);

				const uint64_t now = sceKernelGetProcessTime();
				const uint64_t current = g_frames.load();

				if (current != lastFrames)
				{
					if (stalled)
					{
						ORBIS_WARN("main loop resumed after %.1fs, frame %llu", (double)(now - lastChange) / 1000000.0, (unsigned long long)current);
						stalled = false;
					}

					lastFrames = current;
					lastChange = now;
					continue;
				}

				if (now - lastChange >= 2000000 && (!stalled || now - lastReport >= 5000000))
				{
					stalled = true;
					lastReport = now;
					ORBIS_ERROR("main loop stalled for %.1fs at frame %llu, stage: %s", (double)(now - lastChange) / 1000000.0,
						(unsigned long long)current, g_stage.load());
				}
			}

			return nullptr;
		}
	} // namespace orbis

	OrbisApplication *OrbisApplication::currentApplication = nullptr;

	OrbisApplication::OrbisApplication()
	{
		currentApplication = this;
		active = false;
		quitting = false;
		targetUs = 16667;
		previousUs = sceKernelGetProcessTime();
		frameUs = 0;
		frames = 0;
		reportUs = previousUs;
		reportFrames = 0;
#ifdef LIME_OPENAL // orbis:openal-prims-call
		lime_openal_register_prims();
#endif

		ORBIS_INFO("OrbisApplication created");
		orbis::InputInit();
	}

	OrbisApplication::~OrbisApplication()
	{
		if (currentApplication == this)
		{
			currentApplication = nullptr;
		}
	}

	int OrbisApplication::Exec()
	{
		Init();

		while (active)
		{
			Update();
		}

		return Quit();
	}

	void OrbisApplication::Init()
	{
		active = true;
		previousUs = sceKernelGetProcessTime();
		reportUs = previousUs;
		reportFrames = 0;
		ORBIS_INFO("main loop started, target %.2f ms per frame", (double)targetUs / 1000.0);
		StartWatchdog();
	}

	int OrbisApplication::Quit()
	{
		if (quitting)
		{
			return 0;
		}

		quitting = true;
		active = false;
		orbis::MarkStage("quit");
		orbis::g_watchdogRunning.store(false);
		ORBIS_INFO("quit after %llu frames", (unsigned long long)frames);

		applicationEvent.type = EXIT;
		ApplicationEvent::Dispatch(&applicationEvent);

		orbis::ShadersReport();
		orbis::GpuShutdown();
		ORBIS_INFO("requesting exit");
		sceSystemServiceLoadExec("exit", NULL);

		for (;;)
		{
			sceKernelUsleep(1000000);
		}

		return 0;
	}

	void OrbisApplication::RequestQuit()
	{
		active = false;
	}

	void OrbisApplication::SetFrameRate(double frameRate)
	{
		targetUs = frameRate < 1 ? 0 : (uint64_t)(1000000.0 / frameRate + 0.5);
		ORBIS_INFO("frame rate %.2f (%llu us per frame)", frameRate, (unsigned long long)targetUs);
	}

	bool OrbisApplication::Update()
	{
		orbis::MarkStage("input poll");
		orbis::InputPoll(&gamepadEvent);

		if (!active)
		{
			return active;
		}

		RenderFrame();
		orbis::MarkStage("frame pacing");
		FramePacer();
		++frames;
		orbis::g_frames.store(frames);
		Heartbeat();

		return active;
	}

	void OrbisApplication::RenderFrame()
	{
		const bool trace = frames < 3;
		const uint64_t start = sceKernelGetProcessTime();

		orbis::MarkStage("update event (Haxe onUpdate)");
		applicationEvent.type = UPDATE;
		applicationEvent.deltaTime = (double)frameUs / 1000.0;
		ApplicationEvent::Dispatch(&applicationEvent);

		const uint64_t middle = sceKernelGetProcessTime();

		orbis::MarkStage("render event (Haxe onRender)");
		renderEvent.type = RENDER;
		RenderEvent::Dispatch(&renderEvent);

		if (trace)
		{
			const uint64_t end = sceKernelGetProcessTime();
			ORBIS_INFO("frame %llu: update %.2f ms, render and swap %.2f ms", (unsigned long long)frames, (double)(middle - start) / 1000.0,
				(double)(end - middle) / 1000.0);
		}
	}

	void OrbisApplication::Heartbeat()
	{
		const uint64_t now = sceKernelGetProcessTime();

		if (now - reportUs >= 10000000)
		{
			const double seconds = (double)(now - reportUs) / 1000000.0;
			ORBIS_INFO("heartbeat: frame %llu, %.1f fps", (unsigned long long)frames, (double)(frames - reportFrames) / seconds);
			reportUs = now;
			reportFrames = frames;
		}
	}

	void OrbisApplication::StartWatchdog()
	{
		if (orbis::g_watchdogRunning.exchange(true))
		{
			return;
		}

		pthread_t thread;
		const int result = pthread_create(&thread, nullptr, orbis::WatchdogMain, nullptr);

		if (result != 0)
		{
			orbis::g_watchdogRunning.store(false);
			ORBIS_WARN("watchdog thread not started: %d", result);
			return;
		}

		pthread_detach(thread);
		ORBIS_INFO("watchdog started");
	}

	void OrbisApplication::FramePacer()
	{
		uint64_t now = sceKernelGetProcessTime();
		frameUs = now - previousUs;
		previousUs = now;

		if (frameUs < targetUs)
		{
			sceKernelUsleep((unsigned int)(targetUs - frameUs));
			now = sceKernelGetProcessTime();
			frameUs += now - previousUs;
			previousUs = now;
		}
	}

	Application *CreateApplication()
	{
		return new OrbisApplication();
	}

} // namespace lime
