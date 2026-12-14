package;

import haxe.Json;
import haxe.Timer;
import haxe.io.Bytes;
import sys.FileSystem;
import sys.io.File;
import sys.io.FileOutput;
import sys.thread.Deque;
import sys.thread.Lock;
import sys.thread.Mutex;
import sys.thread.Thread;

class TestError extends haxe.Exception {}

@:cppFileCode('
#include <string.h>
#include <stdlib.h>
#include <signal.h>
#include <pthread.h>
#include <errno.h>
#include <stdio.h>
#include <mutex>
#include <hx/Thread.h>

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

static thread_local int g_funkin_tls_probe = 7;

static void* FunkinRawThreadPlain(void* arg)
{
    FunkinCrashStep("raw thread: running");
    *(int*)arg = 1;
    return 0;
}

static void* FunkinRawThreadTls(void* arg)
{
    FunkinCrashStep("raw thread tls: before thread_local access");
    g_funkin_tls_probe += 1;
    FunkinCrashStep("raw thread tls: after thread_local access");
    *(int*)arg = g_funkin_tls_probe;
    return 0;
}

extern "C" int FunkinRawThreadTest(int useTls)
{
    int result = 0;
    pthread_t thread;
    int rc = pthread_create(&thread, 0, useTls ? FunkinRawThreadTls : FunkinRawThreadPlain, &result);
    if (rc != 0) return -1000 - rc;
    pthread_join(thread, 0);
    return result;
}

static char g_funkin_report[512];

extern "C" const char* FunkinPrimitiveReport()
{
    int used = snprintf(g_funkin_report, sizeof(g_funkin_report),
        "header PTHREAD_MUTEX_NORMAL=%d RECURSIVE=%d ERRORCHECK=%d DEFAULT=%d | EBUSY=%d EDEADLK=%d",
        (int)PTHREAD_MUTEX_NORMAL, (int)PTHREAD_MUTEX_RECURSIVE, (int)PTHREAD_MUTEX_ERRORCHECK,
        (int)PTHREAD_MUTEX_DEFAULT, EBUSY, EDEADLK);

    pthread_mutexattr_t attr;
    pthread_mutex_t mutex;
    int rcInit = pthread_mutexattr_init(&attr);
    int rcType = pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
    int rcMutex = pthread_mutex_init(&mutex, &attr);
    int rcLock = pthread_mutex_lock(&mutex);
    int rcSecond = pthread_mutex_trylock(&mutex);
    int rcUnlock1 = pthread_mutex_unlock(&mutex);
    int rcUnlock2 = pthread_mutex_unlock(&mutex);
    pthread_mutex_destroy(&mutex);
    pthread_mutexattr_destroy(&attr);
    used += snprintf(g_funkin_report + used, sizeof(g_funkin_report) - used,
        " | raw recursive: attr %d settype %d init %d lock %d second %d unlock %d %d",
        rcInit, rcType, rcMutex, rcLock, rcSecond, rcUnlock1, rcUnlock2);

    std::recursive_mutex rm;
    rm.lock();
    bool nested = rm.try_lock();
    if (nested) rm.unlock();
    rm.unlock();
    used += snprintf(g_funkin_report + used, sizeof(g_funkin_report) - used,
        " | std::recursive_mutex nested %s", nested ? "yes" : "NO");

    #ifdef HX_HAS_ATOMIC
    used += snprintf(g_funkin_report + used, sizeof(g_funkin_report) - used, " | HX_HAS_ATOMIC %d", (int)HX_HAS_ATOMIC);
    #else
    used += snprintf(g_funkin_report + used, sizeof(g_funkin_report) - used, " | HX_HAS_ATOMIC undefined");
    #endif
    return g_funkin_report;
}

extern "C" int FunkinRecursiveOk()
{
    std::recursive_mutex rm;
    rm.lock();
    bool nested = rm.try_lock();
    if (nested) rm.unlock();
    rm.unlock();
    return nested ? 1 : 0;
}
')
class Main {
    static inline var DIR = "/data/FridayNative";
    static inline var MB = 1048576.0;

    static var out:FileOutput;
    static var t0:Float = 0;
    static var results:Array<String> = [];
    static var failures = 0;

    static inline function step(msg:String):Void {
        untyped __cpp__('FunkinCrashStep({0}.utf8_str())', msg);
    }

    static function log(msg:String):Void {
        var ms = Std.string(Math.round((Timer.stamp() - t0) * 1000));
        var line = StringTools.lpad(ms, " ", 7) + " ms  " + msg;
        if (out != null) {
            out.writeString(line + "\n");
            out.flush();
        }
    }

    static function check(name:String, ok:Bool, detail:String):Void {
        if (!ok) failures++;
        var mark = ok ? "[ OK ]" : "[FAIL]";
        results.push(mark + "  " + StringTools.rpad(name, " ", 18) + " " + detail);
        log(mark + " " + name + ": " + detail);
    }

    static function run(name:String, test:Void->Void):Void {
        step("test: " + name);
        log("--- " + name);
        try {
            test();
        } catch (e:Dynamic) {
            check(name, false, "uncaught: " + Std.string(e));
        }
    }

    static function usageMb():Float {
        return Math.round(cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE) / MB * 10) / 10;
    }

    static function testSystem():Void {
        var name = Sys.systemName();
        check("Sys.systemName", name == "Orbis", name);
        var parsed = Std.parseFloat("1.5e3");
        var root = Math.sqrt(2);
        check("Math", parsed == 1500 && Math.abs(root - 1.41421356) < 0.0001 && Std.parseInt("0x1F") == 31,
            "parseFloat " + parsed + ", sqrt(2) " + root + ", parseInt(0x1F) " + Std.parseInt("0x1F"));
    }

    static function testExceptions():Void {
        var caught = 0;
        try throw "plain" catch (e:String) if (e == "plain") caught++;
        try throw new TestError("typed") catch (e:TestError) if (e.message == "typed") caught++;
        try throw 42 catch (e:Int) if (e == 42) caught++;
        try {
            try throw "inner" catch (e:Int) {}
        } catch (e:String) {
            if (e == "inner") caught++;
        }
        try Json.parse("{bad json") catch (e:Dynamic) caught++;
        check("Exceptions", caught == 5, caught + " of 5 caught (string, class, int, rethrow, json error)");
    }

    static function testGc():Void {
        var before = usageMb();
        var start = Timer.stamp();
        for (round in 0...5) {
            var keep:Array<Dynamic> = [];
            for (i in 0...200000) keep.push({id: i, name: "n" + i});
            var buf = new StringBuf();
            for (i in 0...20000) buf.add(i);
            keep = null;
            cpp.vm.Gc.run(true);
            log("round " + round + ": usage " + usageMb() + " MB, string " + buf.length + " chars");
        }
        var after = usageMb();
        var ms = Math.round((Timer.stamp() - start) * 1000);
        check("GC", after < before + 64, "usage " + before + " MB -> " + after + " MB, 5 rounds of 200k objects in " + ms + " ms");
    }

    static function testRawThreads():Void {
        var plain:Int = untyped __cpp__('FunkinRawThreadTest(0)');
        check("Raw pthread", plain == 1, "result " + plain + " (expected 1)");
        var tls:Int = untyped __cpp__('FunkinRawThreadTest(1)');
        check("Raw thread_local", tls == 8, "result " + tls + " (expected 8)");
    }

    static function testThreadEmpty():Void {
        var done = new Lock();
        Thread.create(function() {
            step("thread empty: body start");
            done.release();
        });
        var ok = done.wait(10.0);
        check("Thread empty", ok, ok ? "one Haxe thread started and finished" : "no signal within 10 s");
    }

    static function testThreadAlloc():Void {
        var done = new Lock();
        var count = 0;
        Thread.create(function() {
            step("thread alloc: body start");
            var local:Array<String> = [];
            for (i in 0...100000) {
                local.push("s" + i);
                if (local.length > 1000) local = [];
                count++;
            }
            step("thread alloc: body end");
            done.release();
        });
        var ok = done.wait(15.0);
        check("Thread alloc", ok && count == 100000, "count " + count + " of 100000");
    }

    static function testPrimitives():Void {
        var report:String = untyped __cpp__('::String::create(FunkinPrimitiveReport())');
        log(report);
        var nested:Int = untyped __cpp__('FunkinRecursiveOk()');
        check("Recursive mutex", nested == 1, nested == 1 ? "std::recursive_mutex locks twice on one thread" : "second lock on the same thread FAILED");
    }

    static function threadTest(name:String, threads:Int, per:Int, gcOnMain:Bool):Void {
        var mutex = new Mutex();
        var counter = 0;
        var done = new Lock();
        var queue = new Deque<Int>();
        var start = Timer.stamp();

        for (t in 0...threads) {
            var id = t;
            Thread.create(function() {
                step(name + ": thread " + id + " start");
                var local:Array<String> = [];
                for (i in 0...per) {
                    local.push("t" + id + ":" + i);
                    mutex.acquire();
                    counter++;
                    mutex.release();
                    if (local.length > 1000) local = [];
                }
                queue.add(id);
                step(name + ": thread " + id + " end");
                done.release();
            });
        }

        if (gcOnMain) {
            for (i in 0...10) {
                var junk = [for (j in 0...20000) j * 2];
                cpp.vm.Gc.run(i % 2 == 0);
                if (junk.length != 20000) log("unexpected junk length");
            }
        }

        var finished = 0;
        for (t in 0...threads) {
            if (done.wait(15.0)) finished++;
        }
        var ids:Array<Int> = [];
        var value:Null<Int> = queue.pop(false);
        while (value != null) {
            ids.push(value);
            value = queue.pop(false);
        }
        var ms = Math.round((Timer.stamp() - start) * 1000);
        check(name, finished == threads && counter == threads * per && ids.length == threads,
            finished + " of " + threads + " threads finished, counter " + counter + " of " + (threads * per)
            + ", " + ids.length + " messages, " + ms + " ms" + (gcOnMain ? ", GC forced on main" : ""));
    }

    static function testThreads2():Void threadTest("Threads 2", 2, 20000, false);

    static function testThreads4():Void threadTest("Threads 4", 4, 50000, false);

    static function testThreads4Gc():Void threadTest("Threads 4 + GC", 4, 50000, true);

    static function testCold():Void threadTest("Cold 4 + GC", 4, 50000, true);

    static function testStress():Void {
        var before = failures;
        for (round in 0...25) {
            threadTest("Stress " + StringTools.lpad(Std.string(round + 1), "0", 2), 4 + (round % 3) * 2, 30000, true);
        }
        var failed = failures - before;
        check("Stress summary", failed == 0, (25 - failed) + " of 25 rounds passed (4, 6 and 8 threads with forced GC)");
    }

    static function testCollections():Void {
        var names = new Map<String, Int>();
        for (i in 0...10000) names.set("k" + i, i);
        var sum = 0;
        for (k in names.keys()) sum += names.get(k);
        var ids = new Map<Int, String>();
        for (i in 0...10000) ids.set(i, "v" + i);

        var json = Json.stringify({name: "Funkin", bpm: 150.5, notes: [1, 2, 3], nested: {ok: true}});
        var back:Dynamic = Json.parse(json);
        var ok = sum == 49995000 && ids.get(9999) == "v9999" && back.notes.length == 3 && back.nested.ok == true
            && back.bpm == 150.5;
        check("Maps and JSON", ok, "sum " + sum + ", json " + json);

        var text = "ação ♪";
        var bytes = Bytes.ofString(text);
        check("Unicode", text.length == 6 && bytes.length == 10, "length " + text.length + ", utf-8 bytes " + bytes.length);
    }

    static function testTime():Void {
        var date = Date.now();
        var text = DateTools.format(date, "%Y-%m-%d %H:%M:%S");
        var a = Timer.stamp();
        Sys.sleep(0.1);
        var slept = Math.round((Timer.stamp() - a) * 1000);
        check("Date and time", date.getFullYear() >= 2024 && slept >= 90 && slept < 400,
            text + ", Sys.time " + Math.round(Sys.time()) + ", sleep(0.1) took " + slept + " ms");
    }

    static function testFiles():Void {
        var path = DIR + "/io_test.bin";
        var size = 1024 * 1024;
        var data = Bytes.alloc(size);
        for (i in 0...size) data.set(i, i & 255);
        var start = Timer.stamp();
        File.saveBytes(path, data);
        var read = File.getBytes(path);
        var ms = Math.round((Timer.stamp() - start) * 1000);
        var same = read.length == size && read.get(12345) == (12345 & 255) && read.get(size - 1) == ((size - 1) & 255);
        FileSystem.deleteFile(path);
        check("File write/read", same && !FileSystem.exists(path), "1 MB written, read back and deleted in " + ms + " ms");

        var entries = FileSystem.readDirectory("/app0");
        check("Read /app0", entries.length > 0, entries.length + " entries: " + entries.join(", "));
    }

    static function main() {
        step("haxe main: start");
        t0 = Timer.stamp();
        try {
            if (!FileSystem.exists(DIR)) FileSystem.createDirectory(DIR);
            out = File.write(DIR + "/haxe.log", false);
        } catch (e:Dynamic) {
            step("haxe main: could not open haxe.log: " + Std.string(e));
        }

        log("==================================================================");
        log(" FUNKIN' NATIVE  -  Haxe runtime test (FunkinCrew hxcpp)");
        log("==================================================================");

        run("System", testSystem);
        run("Exceptions", testExceptions);
        run("GC", testGc);
        run("Collections", testCollections);
        run("Time", testTime);
        run("Files", testFiles);
        run("Cold 4 + GC", testCold);
        run("Raw threads", testRawThreads);
        run("Thread empty", testThreadEmpty);
        run("Thread alloc", testThreadAlloc);
        run("Primitives", testPrimitives);
        run("Threads 2", testThreads2);
        run("Threads 4", testThreads4);
        run("Threads 4 + GC", testThreads4Gc);
        run("Stress", testStress);

        log("");
        log("SUMMARY  (" + (results.length - failures) + " ok, " + failures + " failed)");
        for (line in results) log("  " + line);

        if (out != null) out.close();
        step("haxe main: finished, " + failures + " failures, requesting exit");
        untyped __cpp__('sceSystemServiceLoadExec("exit", NULL)');
    }
}
