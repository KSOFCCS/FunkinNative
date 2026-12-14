#include "OrbisLog.h"

#include <graphics/PixelFormat.h>
#include <math/Rectangle.h>
#include <system/Clipboard.h>
#include <system/DisplayMode.h>
#include <system/Mutex.h>
#include <system/System.h>
#include <ui/Cursor.h>
#include <ui/FileDialog.h>
#include <ui/KeyCode.h>
#include <ui/Touch.h>
#include <utils/File.h>

#include <orbis/libkernel.h>

#include <mutex>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <string>

namespace lime
{
	namespace
	{
		const char *kAppRoot = "/app0/";
		const char *kDataRoot = "/data/FridayNative/";

		struct OrbisStream
		{
			FILE *file;
			const unsigned char *data;
			int64_t size;
			int64_t position;
		};

		void MakeDirectories(const std::string &path)
		{
			for (size_t i = 1; i < path.size(); ++i)
			{
				if (path[i] == '/')
				{
					sceKernelMkdir(path.substr(0, i).c_str(), 0777);
				}
			}
		}

		std::string Sanitize(const char *text, const char *fallback)
		{
			std::string result = (text && text[0]) ? text : fallback;

			for (char &c : result)
			{
				if (c == '/' || c == '\\' || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|')
				{
					c = '_';
				}
			}

			return result;
		}

		std::string g_clipboard;
		std::mutex g_clipboardMutex;

	} // namespace

	void System::GCEnterBlocking()
	{
		gc_enter_blocking();
	}

	void System::GCExitBlocking()
	{
		gc_exit_blocking();
	}

	void System::GCTryEnterBlocking()
	{
		gc_try_blocking();
	}

	void System::GCTryExitBlocking()
	{
		gc_try_unblocking();
	}

	char *System::GetDeviceModel()
	{
		return strdup("PlayStation 4");
	}

	char *System::GetDeviceVendor()
	{
		return strdup("Sony Interactive Entertainment");
	}

	char *System::GetPlatformLabel()
	{
		return strdup("PlayStation 4");
	}

	char *System::GetPlatformName()
	{
		return strdup("PS4");
	}

	char *System::GetPlatformVersion()
	{
		return NULL;
	}

	bool System::GetAllowScreenTimeout()
	{
		return true;
	}

	bool System::SetAllowScreenTimeout(bool allow)
	{
		return allow;
	}

	char *System::GetDirectory(SystemDirectory type, const char *company, const char *title)
	{
		std::string path;

		switch (type)
		{
			case APPLICATION:
				path = kAppRoot;
				break;

			case APPLICATION_STORAGE:
				path = std::string(kDataRoot) + "storage/" + Sanitize(company, "company") + "/" + Sanitize(title, "title") + "/";
				MakeDirectories(path);
				break;

			case DESKTOP:
			case DOCUMENTS:
			case USER:
				path = kDataRoot;
				MakeDirectories(path);
				break;
		}

		return path.empty() ? nullptr : strdup(path.c_str());
	}

	int System::GetNumDisplays()
	{
		return 1;
	}

	void *System::GetDisplay(int id)
	{
		if (id != 0)
		{
			return alloc_null();
		}

		value display = alloc_empty_object();
		alloc_field(display, val_id("name"), alloc_string("PlayStation 4"));
		alloc_field(display, val_id("bounds"), Rectangle(0, 0, 1920, 1080).Value());
		alloc_field(display, val_id("safeArea"), Rectangle(0, 0, 1920, 1080).Value());
		alloc_field(display, val_id("dpi"), alloc_float(96.0f));
		alloc_field(display, val_id("orientation"), alloc_int(0));

		DisplayMode mode(1920, 1080, RGBA32, 60);
		alloc_field(display, val_id("currentMode"), (value)mode.Value());

		value supportedModes = alloc_array(1);
		val_array_set_i(supportedModes, 0, (value)mode.Value());
		alloc_field(display, val_id("supportedModes"), supportedModes);
		return display;
	}

	int System::GetFirstGyroscopeSensorId()
	{
		return -1;
	}

	int System::GetFirstAccelerometerSensorId()
	{
		return -1;
	}

	double System::GetTimer()
	{
		return (double)sceKernelGetProcessTime() * 1000.0;
	}

	SystemTheme System::GetTheme()
	{
		return DARK;
	}

	void System::OpenFile(const char *path) {}

	void System::OpenURL(const char *url, const char *target)
	{
		ORBIS_INFO("OpenURL ignored: %s", url ? url : "");
	}

	const char *System::GetHint(const char *key)
	{
		return NULL;
	}

	void System::SetHint(const char *key, const char *value) {}

	File::File(const char *path, const char *mode)
	{
		handle = NULL;

		if (!path || !mode)
		{
			return;
		}

		FILE *file = fopen(path, mode);

		if (!file && path[0] != '/')
		{
			std::string full = std::string(kAppRoot) + path;
			file = fopen(full.c_str(), mode);
		}

		if (file)
		{
			OrbisStream *stream = new OrbisStream();
			stream->file = file;
			stream->data = NULL;
			stream->size = 0;
			stream->position = 0;
			handle = stream;
		}
	}

	File::File(Bytes *bytes)
	{
		handle = NULL;

		if (!bytes)
		{
			return;
		}

		OrbisStream *stream = new OrbisStream();
		stream->file = NULL;
		stream->data = bytes->b;
		stream->size = bytes->length;
		stream->position = 0;
		handle = stream;
	}

	bool File::Close()
	{
		if (!handle)
		{
			return false;
		}

		OrbisStream *stream = (OrbisStream *)handle;

		if (stream->file)
		{
			fclose(stream->file);
		}

		delete stream;
		handle = NULL;
		return true;
	}

	bool File::Flush()
	{
		if (!handle)
		{
			return false;
		}

		OrbisStream *stream = (OrbisStream *)handle;
		return stream->file ? fflush(stream->file) == 0 : true;
	}

	size_t File::Read(void *ptr, size_t size)
	{
		if (!handle)
		{
			return -1;
		}

		OrbisStream *stream = (OrbisStream *)handle;

		if (stream->file)
		{
			return fread(ptr, 1, size, stream->file);
		}

		int64_t available = stream->size - stream->position;

		if (available <= 0)
		{
			return 0;
		}

		size_t count = (int64_t)size < available ? size : (size_t)available;
		memcpy(ptr, stream->data + stream->position, count);
		stream->position += count;
		return count;
	}

	int64_t File::Seek(int64_t offset, int whence)
	{
		if (!handle)
		{
			return -1;
		}

		OrbisStream *stream = (OrbisStream *)handle;

		if (stream->file)
		{
			if (fseek(stream->file, (long)offset, whence) != 0)
			{
				return -1;
			}

			return ftell(stream->file);
		}

		int64_t base = whence == SEEK_SET ? 0 : (whence == SEEK_CUR ? stream->position : stream->size);
		int64_t target = base + offset;

		if (target < 0 || target > stream->size)
		{
			return -1;
		}

		stream->position = target;
		return target;
	}

	int64_t File::Tell()
	{
		if (!handle)
		{
			return -1;
		}

		OrbisStream *stream = (OrbisStream *)handle;
		return stream->file ? ftell(stream->file) : stream->position;
	}

	size_t File::Write(const void *ptr, size_t size)
	{
		if (!handle)
		{
			return -1;
		}

		OrbisStream *stream = (OrbisStream *)handle;
		return stream->file ? fwrite(ptr, 1, size, stream->file) : 0;
	}

	Mutex::Mutex()
	{
		mutex = new std::recursive_mutex();
	}

	Mutex::~Mutex()
	{
		if (mutex)
		{
			delete (std::recursive_mutex *)mutex;
		}
	}

	void Mutex::Lock() const
	{
		if (mutex)
		{
			((std::recursive_mutex *)mutex)->lock();
		}
	}

	bool Mutex::TryLock() const
	{
		return mutex ? ((std::recursive_mutex *)mutex)->try_lock() : false;
	}

	void Mutex::Unlock() const
	{
		if (mutex)
		{
			((std::recursive_mutex *)mutex)->unlock();
		}
	}

	char *Clipboard::GetText()
	{
		std::lock_guard<std::mutex> lock(g_clipboardMutex);
		return strdup(g_clipboard.c_str());
	}

	bool Clipboard::HasText()
	{
		std::lock_guard<std::mutex> lock(g_clipboardMutex);
		return !g_clipboard.empty();
	}

	bool Clipboard::SetText(const char *text)
	{
		std::lock_guard<std::mutex> lock(g_clipboardMutex);
		g_clipboard = text ? text : "";
		return true;
	}

	void *Cursor::GetSystemCursor(SystemCursor type)
	{
		return nullptr;
	}

	void FileDialog::OpenDirectory(Window *window, const char *title, std::function<void(const char *const *, int, int)> callback, const char *defaultPath, bool allowMultiple)
	{
		if (callback)
		{
			callback(nullptr, 0, -1);
		}
	}

	void FileDialog::OpenFile(Window *window, const char *title, std::function<void(const char *const *, int, int)> callback, const char **names, const char **patterns, int filterCount, const char *defaultPath, bool allowMultiple)
	{
		if (callback)
		{
			callback(nullptr, 0, -1);
		}
	}

	void FileDialog::SaveFile(Window *window, const char *title, std::function<void(const char *const *, int, int)> callback, const char **names, const char **patterns, int filterCount, const char *defaultPath)
	{
		if (callback)
		{
			callback(nullptr, 0, -1);
		}
	}

	int32_t KeyCode::FromScanCode(int32_t scanCode)
	{
		return scanCode;
	}

	int32_t KeyCode::ToScanCode(int32_t keyCode)
	{
		return keyCode;
	}

	value Touch::GetDevices()
	{
		return alloc_array(0);
	}

	const char *Touch::GetDeviceName(int id)
	{
		return nullptr;
	}

	int Touch::GetDeviceType(int id)
	{
		return 0;
	}

} // namespace lime
