#pragma once

#include <app/Application.h>
#include <events/ApplicationEvent.h>
#include <events/GamepadEvent.h>
#include <events/RenderEvent.h>
#include <events/WindowEvent.h>

#include <stdint.h>

namespace lime
{

	namespace orbis
	{
		void MarkStage(const char *stage);
	}

	class OrbisApplication : public Application
	{
	  public:
		OrbisApplication();
		~OrbisApplication();

		virtual int Exec();
		virtual void Init();
		virtual int Quit();
		virtual void SetFrameRate(double frameRate);
		virtual bool Update();

		void RequestQuit();

		static OrbisApplication *currentApplication;

	  private:
		void RenderFrame();
		void FramePacer();
		void Heartbeat();
		void StartWatchdog();

		bool active;
		bool quitting;
		uint64_t targetUs;
		uint64_t previousUs;
		uint64_t frameUs;
		uint64_t frames;
		uint64_t reportUs;
		uint64_t reportFrames;

		ApplicationEvent applicationEvent;
		GamepadEvent gamepadEvent;
		RenderEvent renderEvent;
		WindowEvent windowEvent;
	};

} // namespace lime
