#include "OrbisWindow.h"

#include "../../bindings/opengl/OpenGLBindings.h"
#include "OrbisApplication.h"
#include "OrbisGpu.h"
#include "OrbisLog.h"

#include <system/DisplayMode.h>

#include <orbis/SystemService.h>

namespace lime
{

	OrbisWindow::OrbisWindow(Application *application, int width, int height, int flags, const char *title)
	{
		currentApplication = application;
		this->flags = flags;
		ready = false;
		closed = false;

		ORBIS_INFO("window \"%s\" %dx%d, flags 0x%08X", title ? title : "", width, height, flags);

		if (!orbis::GpuInit(width, height, true, (flags & WINDOW_FLAG_DEPTH_BUFFER) != 0))
		{
			ORBIS_ERROR("graphics initialization failed, exiting");
			sceSystemServiceLoadExec("exit", NULL);
			return;
		}

		SetVSyncMode((flags & WINDOW_FLAG_VSYNC) ? WINDOW_VSYNC_ON : WINDOW_VSYNC_OFF);
		OpenGLBindings::Init();
		orbis::GpuReportProcAddresses();
		ready = true;
	}

	OrbisWindow::~OrbisWindow() {}

	int OrbisWindow::Alert(int type, const char *message, const char *title, const char **buttons, int count)
	{
		ORBIS_WARN("alert (%d) %s: %s", type, title ? title : "", message ? message : "");
		return 0;
	}

	bool OrbisWindow::SetVSyncMode(int mode)
	{
		return orbis::GpuSetSwapInterval(mode);
	}

	void OrbisWindow::Close()
	{
		if (closed)
		{
			return;
		}

		closed = true;
		ORBIS_INFO("window closed");

		if (OrbisApplication::currentApplication)
		{
			OrbisApplication::currentApplication->RequestQuit();
		}
	}

	void OrbisWindow::ContextFlip()
	{
		if (ready)
		{
			orbis::MarkStage("eglSwapBuffers");
			orbis::GpuSwap();
			orbis::MarkStage("render event (Haxe onRender, after swap)");
		}
	}

	void OrbisWindow::ContextMakeCurrent() {}

	void OrbisWindow::Focus() {}

	void *OrbisWindow::GetHandle()
	{
		return nullptr;
	}

	void *OrbisWindow::GetContext()
	{
		return ready ? orbis::GpuContext() : nullptr;
	}

	int OrbisWindow::GetDisplay()
	{
		return 0;
	}

	void OrbisWindow::GetDisplayMode(DisplayMode *displayMode)
	{
		displayMode->width = 1920;
		displayMode->height = 1080;
		displayMode->pixelFormat = RGBA32;
		displayMode->refreshRate = 60;
	}

	int OrbisWindow::GetHeight()
	{
		return ready ? orbis::GpuHeight() : 1080;
	}

	uint32_t OrbisWindow::GetID()
	{
		return 1;
	}

	bool OrbisWindow::GetMouseLock()
	{
		return false;
	}

	float OrbisWindow::GetOpacity()
	{
		return 1.0f;
	}

	double OrbisWindow::GetScale()
	{
		return 1.0;
	}

	bool OrbisWindow::GetTextInputEnabled()
	{
		return false;
	}

	int OrbisWindow::GetWidth()
	{
		return ready ? orbis::GpuWidth() : 1920;
	}

	int OrbisWindow::GetX()
	{
		return 0;
	}

	int OrbisWindow::GetY()
	{
		return 0;
	}

	void OrbisWindow::Move(int x, int y) {}

	void OrbisWindow::ReadPixels(ImageBuffer *buffer, Rectangle *rect) {}

	void OrbisWindow::Resize(int width, int height) {}

	void OrbisWindow::SetMinimumSize(int width, int height) {}

	void OrbisWindow::SetMaximumSize(int width, int height) {}

	bool OrbisWindow::SetBorderless(bool borderless)
	{
		return true;
	}

	void OrbisWindow::SetCursor(SystemCursor cursor) {}

	void OrbisWindow::SetDisplayMode(DisplayMode *displayMode) {}

	bool OrbisWindow::SetFullscreen(bool fullscreen)
	{
		return true;
	}

	void OrbisWindow::SetIcon(ImageBuffer *imageBuffer) {}

	bool OrbisWindow::SetMaximized(bool maximized)
	{
		return false;
	}

	bool OrbisWindow::SetMinimized(bool minimized)
	{
		return false;
	}

	void OrbisWindow::SetMouseLock(bool mouseLock) {}

	void OrbisWindow::SetOpacity(float opacity) {}

	bool OrbisWindow::SetResizable(bool resizable)
	{
		return false;
	}

	void OrbisWindow::SetTextInputEnabled(bool enabled) {}

	void OrbisWindow::SetTextInputRect(Rectangle *rect) {}

	const char *OrbisWindow::SetTitle(const char *title)
	{
		return title;
	}

	bool OrbisWindow::SetVisible(bool visible)
	{
		return true;
	}

	bool OrbisWindow::SetAlwaysOnTop(bool alwaysOnTop)
	{
		return true;
	}

	void OrbisWindow::WarpMouse(int x, int y) {}

	Window *MakeWindow(Application *application, int width, int height, int flags, const char *title)
	{
		return new OrbisWindow(application, width, height, flags, title);
	}

} // namespace lime
