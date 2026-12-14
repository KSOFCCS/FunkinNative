#pragma once

#include <orbis/libkernel.h>

#include <mutex>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>

namespace lime
{
	namespace orbis
	{
		inline FILE *&LogFile()
		{
			static FILE *file = nullptr;
			return file;
		}

		inline uint64_t &LogStart()
		{
			static uint64_t start = 0;
			return start;
		}

		inline std::mutex &LogMutex()
		{
			static std::mutex mutex;
			return mutex;
		}

		inline void LogWrite(const char *level, const char *fmt, ...)
		{
			std::lock_guard<std::mutex> lock(LogMutex());

			if (!LogFile())
			{
				sceKernelMkdir("/data/FridayNative", 0777);
				sceKernelMkdir("/data/FridayNative/logs", 0777);
				remove("/data/FridayNative/logs/lime.old.log");
				rename("/data/FridayNative/logs/lime.log", "/data/FridayNative/logs/lime.old.log");
				LogFile() = fopen("/data/FridayNative/logs/lime.log", "w");
				LogStart() = sceKernelGetProcessTime();

				if (LogFile())
				{
					fputs("[00:00:00.000] [INFO ] === Funkin' Native - Lime Orbis backend ===\n", LogFile());
					fputs("[00:00:00.000] [INFO ] Native port by KSOFCC from Roberix Studios\n", LogFile());
				}
			}

			char message[768];
			va_list args;
			va_start(args, fmt);
			vsnprintf(message, sizeof(message), fmt, args);
			va_end(args);

			const uint64_t ms = (sceKernelGetProcessTime() - LogStart()) / 1000;
			char line[900];
			snprintf(line, sizeof(line), "[%02u:%02u:%02u.%03u] [%-5s] %s\n", (unsigned)(ms / 3600000), (unsigned)(ms / 60000 % 60),
				(unsigned)(ms / 1000 % 60), (unsigned)(ms % 1000), level, message);
			printf("%s", line);

			if (LogFile())
			{
				fputs(line, LogFile());
				fflush(LogFile());
			}
		}

	} // namespace orbis
} // namespace lime

#define ORBIS_INFO(...) ::lime::orbis::LogWrite("INFO", __VA_ARGS__)
#define ORBIS_WARN(...) ::lime::orbis::LogWrite("WARN", __VA_ARGS__)
#define ORBIS_ERROR(...) ::lime::orbis::LogWrite("ERROR", __VA_ARGS__)
