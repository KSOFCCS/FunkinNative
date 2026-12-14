package;

@:cppFileCode('
#include <string.h>
#include <stdlib.h>
#include <signal.h>
#include <pthread.h>
#include <errno.h>
#include <stdio.h>

extern "C" int sceNetGetDnsInfo() { return -1; }
extern "C" int __cxa_thread_atexit_impl(void (*)(void*), void*, void*) { return 0; }
extern "C" int sceKernelMkdir(const char*, unsigned int);
extern "C" unsigned long sceKernelGetProcessTime(void);
extern "C" int sceKernelOpen(const char*, int, unsigned int);
extern "C" long sceKernelWrite(int, const void*, unsigned long);
extern "C" int sceSystemServiceLoadExec(const char*, char* const*);
extern "C" int sceKernelUsleep(unsigned int);

static int g_funkin_fd = -1;
static int g_funkin_tried = 0;
static unsigned long g_funkin_t0 = 0;

static void FunkinWrite(const char* s)
{
    if (g_funkin_fd < 0) return;
    unsigned long n = 0;
    while (s[n]) n++;
    sceKernelWrite(g_funkin_fd, s, n);
}

static void FunkinWriteHex(unsigned long v)
{
    const char* digits = "0123456789abcdef";
    char b[17];
    for (int i = 0; i < 16; i++) b[i] = digits[(v >> ((15 - i) * 4)) & 15];
    b[16] = 0;
    FunkinWrite(b);
}

static void FunkinWriteDec(unsigned long v)
{
    char b[24];
    int n = 0;
    char t[24];
    if (v == 0) t[n++] = 48;
    while (v > 0 && n < 22) { t[n++] = (char)(48 + (v % 10)); v /= 10; }
    for (int i = 0; i < n; i++) b[i] = t[n - 1 - i];
    b[n] = 0;
    FunkinWrite(b);
}

static void FunkinOpen()
{
    if (g_funkin_tried) return;
    g_funkin_tried = 1;
    g_funkin_t0 = sceKernelGetProcessTime();
    sceKernelMkdir("/data/FridayNative", 0777);
    g_funkin_fd = sceKernelOpen("/data/FridayNative/crash.log", 0x0001 | 0x0200 | 0x0400, 0777);
}

static void FunkinStamp()
{
    FunkinWriteDec((sceKernelGetProcessTime() - g_funkin_t0) / 1000);
    FunkinWrite(" ms  ");
}

extern "C" void FunkinCrashStep(const char* msg)
{
    FunkinOpen();
    if (g_funkin_fd < 0) return;
    FunkinStamp();
    FunkinWrite(msg);
    FunkinWrite("\\n");
}

static const char* FunkinSigName(int sig)
{
    if (sig == SIGSEGV) return "SIGSEGV";
    if (sig == SIGBUS) return "SIGBUS";
    if (sig == SIGILL) return "SIGILL";
    if (sig == SIGFPE) return "SIGFPE";
    if (sig == SIGABRT) return "SIGABRT";
    if (sig == SIGTRAP) return "SIGTRAP";
    return "signal";
}

static void FunkinReg(const char* name, unsigned long v)
{
    FunkinWrite("          ");
    FunkinWrite(name);
    FunkinWrite(" ");
    FunkinWriteHex(v);
    FunkinWrite("\\n");
}

extern "C" void FunkinCrashHandler(int sig, void* arg2, void* arg3)
{
    static volatile int busy = 0;
    if (__sync_lock_test_and_set(&busy, 1))
    {
        for (;;) sceKernelUsleep(1000000);
    }
    FunkinOpen();
    FunkinWrite("\\n");
    FunkinStamp();
    FunkinWrite("CRASH  ");
    FunkinWrite(FunkinSigName(sig));
    FunkinWrite(" (");
    FunkinWriteDec((unsigned long)sig);
    FunkinWrite(")\\n");
    FunkinReg("thread", (unsigned long)pthread_self());
    FunkinReg("raw arg2", (unsigned long)arg2);
    FunkinReg("raw arg3", (unsigned long)arg3);
    FunkinWrite("          handler address (reference) ");
    FunkinWriteHex((unsigned long)&FunkinCrashHandler);
    FunkinWrite("\\n");
    unsigned long c = (unsigned long)arg3;
    if (c > 0x10000 && (c & 7) == 0)
    {
        unsigned long* w = (unsigned long*)c;
        FunkinWrite("          assumed rip ");
        FunkinWriteHex(w[28]);
        FunkinWrite("  rsp ");
        FunkinWriteHex(w[31]);
        FunkinWrite("  rbp ");
        FunkinWriteHex(w[17]);
        FunkinWrite("  fault address ");
        FunkinWriteHex(w[25]);
        FunkinWrite("\\n");
        FunkinReg("trapno/fs/gs", w[24]);
        FunkinReg("err", w[27]);
        FunkinReg("rflags", w[30]);
        FunkinReg("rax", w[15]);
        FunkinReg("rbx", w[16]);
        FunkinReg("rcx", w[12]);
        FunkinReg("rdx", w[11]);
        FunkinReg("rsi", w[10]);
        FunkinReg("rdi", w[9]);
        FunkinReg("r8", w[13]);
        FunkinReg("r9", w[14]);
        FunkinReg("r10", w[18]);
        FunkinReg("r11", w[19]);
        FunkinReg("r12", w[20]);
        FunkinReg("r13", w[21]);
        FunkinReg("r14", w[22]);
        FunkinReg("r15", w[23]);
        unsigned long sp = w[31];
        if (sp > 0x10000 && (sp & 7) == 0)
        {
            unsigned long* stack = (unsigned long*)sp;
            for (int i = 0; i < 64; i++)
            {
                FunkinWrite("          stack[");
                FunkinWriteDec((unsigned long)i);
                FunkinWrite("] ");
                FunkinWriteHex(stack[i]);
                FunkinWrite("\\n");
            }
        }
    }
    FunkinWrite("          end of crash report\\n");
    _Exit(1);
}

static void FunkinAtExit()
{
    FunkinCrashStep("process exit (atexit)");
}

static void FunkinCrashInit()
{
    static int done = 0;
    if (done) return;
    done = 1;
    FunkinCrashStep("crash log opened");

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    *(void**)&sa = (void*)FunkinCrashHandler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    int signals[6] = { SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT, SIGTRAP };
    int installed = 0;
    for (int i = 0; i < 6; i++)
    {
        if (sigaction(signals[i], &sa, 0) == 0) installed++;
    }
    FunkinStamp();
    FunkinWrite("signal handlers installed: ");
    FunkinWriteDec((unsigned long)installed);
    FunkinWrite(" of 6\\n");
    atexit(FunkinAtExit);
}

__attribute__((constructor(101))) static void FunkinCtorEarly()
{
    FunkinCrashStep("static constructor reached (priority 101)");
    FunkinCrashInit();
}

__attribute__((constructor)) static void FunkinCtorLate()
{
    FunkinCrashStep("static constructor reached (default priority)");
    FunkinCrashInit();
}
')
class CrashLog
{
	public static function step(message:String):Void
	{
		untyped __cpp__('FunkinCrashStep({0}.utf8_str())', message);
	}
}
