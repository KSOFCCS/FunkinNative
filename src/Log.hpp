#pragma once

#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include <orbis/SystemService.h>
#include <orbis/libkernel.h>

class Log {
public:
    enum class Level { Debug, Info, Warn, Error, Fatal };
    enum class Result { Ok, Warn, Fail };

    static void Init(const char* title, const char* path) {
        if (s_file) return;
        s_start_us = sceKernelGetProcessTime();

        sceKernelMkdir("/data/FridayNative", 0777);
        s_file = fopen(path, "w");
        if (!s_file) s_file = fopen("/mnt/usb0/funkinnative.log", "w");
        if (!s_file) s_file = fopen("/app0/log.txt", "w");

        Raw("%s\n", kRule);
        Raw(" FUNKIN' NATIVE  -  %s\n", title);
        Raw(" build %s %s\n", __DATE__, __TIME__);
        Raw("%s\n", kRule);
    }

    // Starts a section: "[ EGL ]".
    static void Section(const char* title) { Raw("\n[ %s ]\n", title); }

    static void Debug(const char* fmt, ...) {
        va_list a;
        va_start(a, fmt);
        Write(Level::Debug, fmt, a);
        va_end(a);
    }
    static void Info(const char* fmt, ...) {
        va_list a;
        va_start(a, fmt);
        Write(Level::Info, fmt, a);
        va_end(a);
    }
    static void Warn(const char* fmt, ...) {
        va_list a;
        va_start(a, fmt);
        Write(Level::Warn, fmt, a);
        va_end(a);
    }
    static void Error(const char* fmt, ...) {
        va_list a;
        va_start(a, fmt);
        Write(Level::Error, fmt, a);
        va_end(a);
    }

    // "key ............ value", aligned.
    static void Value(const char* key, const char* fmt, ...) {
        char value[512];
        va_list a;
        va_start(a, fmt);
        vsnprintf(value, sizeof(value), fmt, a);
        va_end(a);

        char dots[40];
        const size_t key_len = strlen(key);
        size_t n = key_len < 30 ? 30 - key_len : 2;
        if (n >= sizeof(dots)) n = sizeof(dots) - 1;
        memset(dots, '.', n);
        dots[n] = 0;
        Info("%s %s %s", key, dots, value);
    }

    // A space-separated list (extensions), wrapped in columns.
    static void List(const char* title, const char* text) {
        if (!text || !*text) {
            Value(title, "(none)");
            return;
        }
        int count = 0;
        for (const char* p = text; *p;) {
            while (*p == ' ') ++p;
            if (!*p) break;
            ++count;
            while (*p && *p != ' ') ++p;
        }
        Value(title, "%d", count);

        char line[256] = {0};
        size_t used = 0;
        int in_line = 0;
        for (const char* p = text; *p;) {
            while (*p == ' ') ++p;
            if (!*p) break;
            const char* end = p;
            while (*end && *end != ' ') ++end;
            size_t n = (size_t)(end - p);
            if (n > 40) n = 40;
            char cell[48];
            snprintf(cell, sizeof(cell), "%-40.*s", (int)n, p);
            used += (size_t)snprintf(line + used, sizeof(line) - used, "%s", cell);
            if (++in_line == 2) {
                Raw("%*s%s\n", kIndent, "", Trim(line));
                used = 0;
                in_line = 0;
                line[0] = 0;
            }
            p = end;
        }
        if (in_line) Raw("%*s%s\n", kIndent, "", Trim(line));
    }

    // Records a result for the summary and logs it.
    static void Check(const char* name, Result result, const char* fmt, ...) {
        if (s_check_count >= kMaxChecks) return;
        CheckEntry& entry = s_checks[s_check_count++];
        snprintf(entry.name, sizeof(entry.name), "%s", name);
        va_list a;
        va_start(a, fmt);
        vsnprintf(entry.detail, sizeof(entry.detail), fmt, a);
        va_end(a);
        entry.result = result;
        const Level level = result == Result::Ok     ? Level::Info
                            : result == Result::Warn ? Level::Warn
                                                     : Level::Error;
        Emit(level, "%s: %s", entry.name, entry.detail);
    }

    // Logs, writes the summary, closes the log and leaves the application.
    static void Fatal(const char* fmt, ...) {
        char message[512];
        va_list a;
        va_start(a, fmt);
        vsnprintf(message, sizeof(message), fmt, a);
        va_end(a);
        Emit(Level::Fatal, "%s", message);

        Close("stopped by a fatal error");
        sceKernelUsleep(2000000);
        sceSystemServiceLoadExec("exit", NULL);
        for (;;) sceKernelUsleep(1000000);
    }

    static void Close(const char* reason = "normal exit") {
        if (!s_file) return;
        WriteSummary();
        Raw("\n log closed after %.3f s: %s\n%s\n", Elapsed(), reason, kRule);
        fclose(s_file);
        s_file = nullptr;
    }

    // Writes the summary now (also used by a watchdog when the program
    // hangs: the log then has the summary even if it never closes).
    static void WriteSummary() {
        int ok = 0, warn = 0, fail = 0;
        for (int i = 0; i < s_check_count; ++i) {
            if (s_checks[i].result == Result::Ok) ++ok;
            else if (s_checks[i].result == Result::Warn) ++warn;
            else ++fail;
        }
        Raw("\n%s\n SUMMARY  (%d ok, %d warning, %d failed)\n%s\n", kRule, ok,
            warn, fail, kRule);
        for (int i = 0; i < s_check_count; ++i) {
            const char* mark = s_checks[i].result == Result::Ok     ? "[ OK ]"
                               : s_checks[i].result == Result::Warn ? "[WARN]"
                                                                     : "[FAIL]";
            Raw("  %s  %-24s %s\n", mark, s_checks[i].name, s_checks[i].detail);
        }
    }

    // Seconds since Log::Init.
    static double Elapsed() {
        return (double)(sceKernelGetProcessTime() - s_start_us) / 1000000.0;
    }

private:
    static constexpr const char* kRule =
        "==================================================================";
    static constexpr int kIndent = 26;
    static constexpr int kMaxChecks = 32;

    struct CheckEntry {
        char name[32];
        char detail[160];
        Result result;
    };

    static FILE* s_file;
    static uint64_t s_start_us;
    static CheckEntry s_checks[kMaxChecks];
    static int s_check_count;

    static const char* LevelName(Level level) {
        switch (level) {
            case Level::Debug: return "TRACE";
            case Level::Info:  return "INFO ";
            case Level::Warn:  return "WARN ";
            case Level::Error: return "ERROR";
            case Level::Fatal: return "FATAL";
        }
        return "     ";
    }

    static char* Trim(char* text) {
        size_t n = strlen(text);
        while (n && text[n - 1] == ' ') text[--n] = 0;
        return text;
    }

    static void Raw(const char* fmt, ...) {
        char text[1024];
        va_list a;
        va_start(a, fmt);
        vsnprintf(text, sizeof(text), fmt, a);
        va_end(a);
        printf("%s", text);
        if (s_file) {
            fputs(text, s_file);
            fflush(s_file);
        }
    }

    static void Emit(Level level, const char* fmt, ...) {
        va_list a;
        va_start(a, fmt);
        Write(level, fmt, a);
        va_end(a);
    }

    static void Write(Level level, const char* fmt, va_list args) {
        char message[900];
        vsnprintf(message, sizeof(message), fmt, args);
        // "  12.345s  INFO   message"
        Raw("%9.3fs  %s  %s\n", Elapsed(), LevelName(level), message);
    }
};

FILE* Log::s_file = nullptr;
uint64_t Log::s_start_us = 0;
Log::CheckEntry Log::s_checks[Log::kMaxChecks];
int Log::s_check_count = 0;