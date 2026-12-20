package hxcpp;

#if cpp
@:cppFileCode('
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <atomic>
#if defined(_WIN32)
#include <windows.h>
#include <process.h>
#else
#include <signal.h>
#include <unistd.h>
#include <fcntl.h>
#include <dlfcn.h>
#if defined(__ANDROID__)
#include <unwind.h>
#elif defined(__APPLE__) || defined(__GLIBC__)
#include <execinfo.h>
#define HXCPP_CRASH_EXECINFO 1
#endif
#endif

static char hxcpp_crash_dir[1024] = {0};
static char hxcpp_crash_app[256] = {0};
static char hxcpp_crash_info[8192] = {0};
static std::atomic<int> hxcpp_crash_busy(0);
static bool hxcpp_crash_installed = false;

static int hxcpp_crash_number(char* out, long long value, int base, int width)
{
   char digits[32];
   int count = 0;
   bool negative = value < 0 && base == 10;
   unsigned long long rest = negative ? (unsigned long long)(-value) : (unsigned long long)value;
   do
   {
      int digit = (int)(rest % base);
      digits[count++] = (char)(digit < 10 ? 48 + digit : 87 + digit);
      rest /= base;
   } while (rest > 0 && count < 30);
   while (count < width && count < 30) digits[count++] = 48;
   int length = 0;
   if (negative) out[length++] = 45;
   while (count > 0) out[length++] = digits[--count];
   out[length] = 0;
   return length;
}

#if defined(_WIN32)
typedef HANDLE hxcpp_crash_file;
static void hxcpp_crash_write(hxcpp_crash_file file, const char* text)
{
   if (text == NULL) return;
   DWORD written = 0;
   WriteFile(file, text, (DWORD)strlen(text), &written, NULL);
}
#else
typedef int hxcpp_crash_file;
static void hxcpp_crash_write(hxcpp_crash_file file, const char* text)
{
   if (text == NULL) return;
   size_t length = strlen(text);
   while (length > 0)
   {
      ssize_t written = write(file, text, length);
      if (written <= 0) return;
      text += written;
      length -= (size_t)written;
   }
}
#endif

static void hxcpp_crash_write_number(hxcpp_crash_file file, long long value, int base, int width)
{
   char text[40];
   hxcpp_crash_number(text, value, base, width);
   hxcpp_crash_write(file, text);
}

static void hxcpp_crash_write_haxe_stack(hxcpp_crash_file file)
{
#ifdef HXCPP_STACK_TRACE
   hx::StackContext* context = hx::StackContext::getCurrent();
   if (context == NULL) return;
   int depth = context->getDepth();
   if (depth <= 0) return;
   hxcpp_crash_write(file, "\\nHaxe stack:\\n");
   for (int i = depth - 1; i >= 0 && i >= depth - 128; i--)
   {
      hx::StackFrame* frame = context->getStackFrame(i);
      if (frame == NULL || frame->position == NULL) continue;
      hxcpp_crash_write(file, "  ");
      hxcpp_crash_write(file, frame->position->className);
      hxcpp_crash_write(file, ".");
      hxcpp_crash_write(file, frame->position->functionName);
      hxcpp_crash_write(file, " (");
      hxcpp_crash_write(file, frame->position->fileName);
      hxcpp_crash_write(file, ":");
      #ifdef HXCPP_STACK_LINE
      hxcpp_crash_write_number(file, frame->lineNumber, 10, 0);
      #else
      hxcpp_crash_write_number(file, frame->position->firstLineNumber, 10, 0);
      #endif
      hxcpp_crash_write(file, ")\\n");
   }
#endif
}

static hxcpp_crash_file hxcpp_crash_open(const char* reason)
{
   char path[1400];
   strcpy(path, hxcpp_crash_dir);
   size_t length = strlen(path);
   if (length > 0 && path[length - 1] != 47 && path[length - 1] != 92) strcat(path, "/");
   strcat(path, "crash-");
   char number[40];
   hxcpp_crash_number(number, (long long)time(NULL), 10, 0);
   strcat(path, number);
   strcat(path, "-");
#if defined(_WIN32)
   hxcpp_crash_number(number, (long long)GetCurrentProcessId(), 10, 0);
#else
   hxcpp_crash_number(number, (long long)getpid(), 10, 0);
#endif
   strcat(path, number);
   strcat(path, ".txt");
#if defined(_WIN32)
   HANDLE file = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
   if (file == INVALID_HANDLE_VALUE) return file;
#else
   int file = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0644);
   if (file < 0) return file;
#endif
   hxcpp_crash_write(file, "Crash report\\n");
   if (hxcpp_crash_app[0] != 0)
   {
      hxcpp_crash_write(file, "App: ");
      hxcpp_crash_write(file, hxcpp_crash_app);
      hxcpp_crash_write(file, "\\n");
   }
   hxcpp_crash_write(file, "Time: ");
   hxcpp_crash_write_number(file, (long long)time(NULL), 10, 0);
   hxcpp_crash_write(file, "\\nReason: ");
   hxcpp_crash_write(file, reason);
   hxcpp_crash_write(file, "\\n");
   return file;
}

static void hxcpp_crash_close(hxcpp_crash_file file)
{
   if (hxcpp_crash_info[0] != 0)
   {
      hxcpp_crash_write(file, "\\nInfo:\\n");
      hxcpp_crash_write(file, hxcpp_crash_info);
   }
   hxcpp_crash_write_haxe_stack(file);
#if defined(_WIN32)
   CloseHandle(file);
#else
   close(file);
#endif
}

#if defined(_WIN32)
static LPTOP_LEVEL_EXCEPTION_FILTER hxcpp_crash_previous = NULL;

static const char* hxcpp_crash_code_name(DWORD code)
{
   switch (code)
   {
      case EXCEPTION_ACCESS_VIOLATION: return "EXCEPTION_ACCESS_VIOLATION";
      case EXCEPTION_STACK_OVERFLOW: return "EXCEPTION_STACK_OVERFLOW";
      case EXCEPTION_ILLEGAL_INSTRUCTION: return "EXCEPTION_ILLEGAL_INSTRUCTION";
      case EXCEPTION_INT_DIVIDE_BY_ZERO: return "EXCEPTION_INT_DIVIDE_BY_ZERO";
      case EXCEPTION_ARRAY_BOUNDS_EXCEEDED: return "EXCEPTION_ARRAY_BOUNDS_EXCEEDED";
      case EXCEPTION_IN_PAGE_ERROR: return "EXCEPTION_IN_PAGE_ERROR";
      case EXCEPTION_PRIV_INSTRUCTION: return "EXCEPTION_PRIV_INSTRUCTION";
      default: return "EXCEPTION";
   }
}

static LONG WINAPI hxcpp_crash_filter(EXCEPTION_POINTERS* info)
{
   if (hxcpp_crash_busy.exchange(1) != 0) return EXCEPTION_CONTINUE_SEARCH;
   DWORD code = info != NULL && info->ExceptionRecord != NULL ? info->ExceptionRecord->ExceptionCode : 0;
   HANDLE file = hxcpp_crash_open(hxcpp_crash_code_name(code));
   if (file != INVALID_HANDLE_VALUE)
   {
      hxcpp_crash_write(file, "Code: 0x");
      hxcpp_crash_write_number(file, (long long)code, 16, 8);
      if (info != NULL && info->ExceptionRecord != NULL)
      {
         hxcpp_crash_write(file, "\\nAddress: 0x");
         hxcpp_crash_write_number(file, (long long)(size_t)info->ExceptionRecord->ExceptionAddress, 16, 0);
      }
      hxcpp_crash_write(file, "\\n\\nNative stack:\\n");
      void* frames[64];
      USHORT count = CaptureStackBackTrace(0, 64, frames, NULL);
      for (USHORT i = 0; i < count; i++)
      {
         HMODULE module = NULL;
         char name[MAX_PATH] = {0};
         if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCSTR)frames[i], &module))
            GetModuleFileNameA(module, name, MAX_PATH);
         hxcpp_crash_write(file, "  ");
         const char* base = strrchr(name, 92);
         hxcpp_crash_write(file, base != NULL ? base + 1 : (name[0] != 0 ? name : "?"));
         hxcpp_crash_write(file, " +0x");
         hxcpp_crash_write_number(file, (long long)((size_t)frames[i] - (size_t)module), 16, 0);
         hxcpp_crash_write(file, "\\n");
      }
      hxcpp_crash_close(file);
   }
   return hxcpp_crash_previous != NULL ? hxcpp_crash_previous(info) : EXCEPTION_CONTINUE_SEARCH;
}
#else
static const int hxcpp_crash_signals[] = { SIGSEGV, SIGABRT, SIGBUS, SIGFPE, SIGILL, SIGTRAP };
static struct sigaction hxcpp_crash_previous[6];
static char* hxcpp_crash_stack = NULL;

static const char* hxcpp_crash_signal_name(int signal)
{
   switch (signal)
   {
      case SIGSEGV: return "SIGSEGV (bad memory access)";
      case SIGABRT: return "SIGABRT (abort)";
      case SIGBUS: return "SIGBUS (bus error)";
      case SIGFPE: return "SIGFPE (arithmetic error)";
      case SIGILL: return "SIGILL (illegal instruction)";
      case SIGTRAP: return "SIGTRAP (trap)";
      default: return "signal";
   }
}

static void hxcpp_crash_write_frame(int file, void* address)
{
   Dl_info info;
   hxcpp_crash_write(file, "  ");
   if (dladdr(address, &info) != 0)
   {
      const char* module = info.dli_fname != NULL ? strrchr(info.dli_fname, 47) : NULL;
      hxcpp_crash_write(file, module != NULL ? module + 1 : (info.dli_fname != NULL ? info.dli_fname : "?"));
      hxcpp_crash_write(file, " +0x");
      hxcpp_crash_write_number(file, (long long)((size_t)address - (size_t)info.dli_fbase), 16, 0);
      if (info.dli_sname != NULL)
      {
         hxcpp_crash_write(file, " ");
         hxcpp_crash_write(file, info.dli_sname);
      }
   }
   else
   {
      hxcpp_crash_write(file, "0x");
      hxcpp_crash_write_number(file, (long long)(size_t)address, 16, 0);
   }
   hxcpp_crash_write(file, "\\n");
}

#if defined(__ANDROID__)
struct hxcpp_crash_unwind
{
   void** frames;
   int count;
   int capacity;
};

static _Unwind_Reason_Code hxcpp_crash_unwind_step(struct _Unwind_Context* context, void* arg)
{
   hxcpp_crash_unwind* state = (hxcpp_crash_unwind*)arg;
   uintptr_t pc = _Unwind_GetIP(context);
   if (pc != 0)
   {
      if (state->count >= state->capacity) return _URC_END_OF_STACK;
      state->frames[state->count++] = (void*)pc;
   }
   return _URC_NO_REASON;
}
#endif

static void hxcpp_crash_signal(int signal, siginfo_t* info, void* context)
{
   (void)context;
   if (hxcpp_crash_busy.exchange(1) == 0)
   {
      int file = hxcpp_crash_open(hxcpp_crash_signal_name(signal));
      if (file >= 0)
      {
         hxcpp_crash_write(file, "Signal: ");
         hxcpp_crash_write_number(file, signal, 10, 0);
         if (info != NULL)
         {
            hxcpp_crash_write(file, "\\nAddress: 0x");
            hxcpp_crash_write_number(file, (long long)(size_t)info->si_addr, 16, 0);
         }
         hxcpp_crash_write(file, "\\n\\nNative stack:\\n");
         void* frames[64];
         int count = 0;
#if defined(__ANDROID__)
         hxcpp_crash_unwind state = { frames, 0, 64 };
         _Unwind_Backtrace(hxcpp_crash_unwind_step, &state);
         count = state.count;
#elif defined(HXCPP_CRASH_EXECINFO)
         count = backtrace(frames, 64);
#endif
         for (int i = 0; i < count; i++) hxcpp_crash_write_frame(file, frames[i]);
         hxcpp_crash_close(file);
      }
   }
   for (int i = 0; i < 6; i++)
   {
      if (hxcpp_crash_signals[i] == signal)
      {
         sigaction(signal, &hxcpp_crash_previous[i], NULL);
         break;
      }
   }
   raise(signal);
}
#endif

static bool hxcpp_crash_install(const char* directory, const char* app)
{
   if (directory == NULL || strlen(directory) >= sizeof(hxcpp_crash_dir) - 1) return false;
   strcpy(hxcpp_crash_dir, directory);
   if (app != NULL)
   {
      strncpy(hxcpp_crash_app, app, sizeof(hxcpp_crash_app) - 1);
      hxcpp_crash_app[sizeof(hxcpp_crash_app) - 1] = 0;
   }
   if (hxcpp_crash_installed) return true;
#if defined(_WIN32)
   hxcpp_crash_previous = SetUnhandledExceptionFilter(hxcpp_crash_filter);
#else
#if defined(HXCPP_CRASH_EXECINFO)
   void* warm[2];
   backtrace(warm, 2);
#endif
   const size_t size = 65536;
   hxcpp_crash_stack = (char*)malloc(size);
   if (hxcpp_crash_stack != NULL)
   {
      stack_t stack;
      stack.ss_sp = hxcpp_crash_stack;
      stack.ss_size = size;
      stack.ss_flags = 0;
      sigaltstack(&stack, NULL);
   }
   struct sigaction action;
   memset(&action, 0, sizeof(action));
   action.sa_sigaction = hxcpp_crash_signal;
   action.sa_flags = SA_SIGINFO | SA_ONSTACK;
   sigemptyset(&action.sa_mask);
   for (int i = 0; i < 6; i++) sigaction(hxcpp_crash_signals[i], &action, &hxcpp_crash_previous[i]);
#endif
   hxcpp_crash_installed = true;
   return true;
}

static void hxcpp_crash_set_info(const char* text)
{
   if (text == NULL)
   {
      hxcpp_crash_info[0] = 0;
      return;
   }
   strncpy(hxcpp_crash_info, text, sizeof(hxcpp_crash_info) - 1);
   hxcpp_crash_info[sizeof(hxcpp_crash_info) - 1] = 0;
}

')
#end
class CrashReport
{
   public static var directory(default, null):Null<String> = null;
   public static var installed(default, null):Bool = false;

   static var info:Map<String, String> = new Map();
   static var infoOrder:Array<String> = [];

   /**
    * Writes a report into `dir` when the game crashes: a bad memory access, an abort, a division by zero
    * or an illegal instruction on Linux, macOS, Android and iOS, and an unhandled exception on Windows.
    * The report has the native stack (module and offset, with symbol names when the binary keeps them),
    * the Haxe stack when the build has HXCPP_STACK_TRACE, and every value from `set()`.
    * The crash still reaches the system afterwards, so Android tombstones and Windows error reports keep working.
    */
   public static function install(dir:String, ?app:String, handleCritical:Bool = true):Bool
   {
      #if cpp
      if (dir == null || dir == "") return false;
      try
      {
         if (!sys.FileSystem.exists(dir)) sys.FileSystem.createDirectory(dir);
      }
      catch (_:Dynamic)
      {
         return false;
      }
      directory = dir;
      final name:String = app != null ? app : "";
      installed = untyped __cpp__('hxcpp_crash_install({0}.utf8_str(), {1}.utf8_str())', dir, name);
      if (installed && handleCritical) untyped __cpp__('__hxcpp_set_critical_error_handler({0})', onCritical);
      return installed;
      #else
      return false;
      #end
   }

   /**
    * Keeps a value that goes into the next crash report, such as the current state, song or mod.
    */
   public static function set(key:String, value:Dynamic):Void
   {
      if (!info.exists(key)) infoOrder.push(key);
      info.set(key, Std.string(value));
      flushInfo();
   }

   public static function remove(key:String):Void
   {
      if (!info.exists(key)) return;
      info.remove(key);
      infoOrder.remove(key);
      flushInfo();
   }

   /**
    * Writes a report for a Haxe exception, for an uncaught error handler.
    * Returns the path of the report.
    */
   public static function writeException(error:Dynamic, ?stack:Array<haxe.CallStack.StackItem>):Null<String>
   {
      #if sys
      if (directory == null) return null;
      if (stack == null) stack = haxe.CallStack.exceptionStack();
      var lines:Array<String> = ["Crash report", "Time: " + Std.int(Date.now().getTime() / 1000), "Reason: uncaught exception", "Error: " + Std.string(error), "", "Haxe stack:"];
      for (item in stack) lines.push("  " + itemText(item));
      if (infoOrder.length > 0)
      {
         lines.push("");
         lines.push("Info:");
         for (key in infoOrder) lines.push(key + ": " + info.get(key));
      }
      var path:String = haxe.io.Path.join([directory, 'crash-${Std.int(Date.now().getTime() / 1000)}-exception.txt']);
      try
      {
         sys.io.File.saveContent(path, lines.join("\n") + "\n");
         return path;
      }
      catch (_:Dynamic) {}
      #end
      return null;
   }

   /**
    * Reports left by earlier runs, newest first. Read them on the next start to show or send them.
    */
   public static function pending(?dir:String):Array<String>
   {
      #if sys
      var folder:Null<String> = dir != null ? dir : directory;
      if (folder == null || !sys.FileSystem.exists(folder)) return [];
      var files:Array<String> = [for (name in sys.FileSystem.readDirectory(folder)) if (StringTools.startsWith(name, "crash-") && StringTools.endsWith(name, ".txt")) haxe.io.Path.join([folder, name])];
      files.sort((a, b) -> Reflect.compare(b, a));
      return files;
      #else
      return [];
      #end
   }

   /**
    * The reason line of a report, such as `SIGSEGV (bad memory access)`.
    */
   public static function reason(path:String):Null<String>
   {
      #if sys
      try
      {
         for (line in sys.io.File.getContent(path).split("\n"))
            if (StringTools.startsWith(line, "Reason: ")) return line.substr(8);
      }
      catch (_:Dynamic) {}
      #end
      return null;
   }

   /**
    * Deletes reports that were already handled.
    */
   public static function clear(?dir:String):Int
   {
      var removed:Int = 0;
      #if sys
      for (path in pending(dir))
      {
         try
         {
            sys.FileSystem.deleteFile(path);
            removed++;
         }
         catch (_:Dynamic) {}
      }
      #end
      return removed;
   }

   static function onCritical(message:String):Void
   {
      #if sys
      writeException("critical error: " + message, haxe.CallStack.callStack());
      #end
      throw message;
   }

   static function flushInfo():Void
   {
      #if cpp
      var text:String = [for (key in infoOrder) key + ": " + info.get(key)].join("\n");
      if (text.length > 0) text += "\n";
      untyped __cpp__('hxcpp_crash_set_info({0}.utf8_str())', text);
      #end
   }

   static function itemText(item:haxe.CallStack.StackItem):String
   {
      return switch (item)
      {
         case FilePos(inner, file, line, _): (inner != null ? itemText(inner) + " " : "") + '($file:$line)';
         case Method(className, method): '$className.$method';
         case LocalFunction(index): 'local function #$index';
         case Module(name): name;
         case CFunction: "C function";
      }
   }
}
