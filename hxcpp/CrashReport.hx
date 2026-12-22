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
#if defined(__APPLE__)
#include <TargetConditionals.h>
#include <mach/mach.h>
#include <mach-o/loader.h>
#include <sys/sysctl.h>
#include <sys/ucontext.h>
#include <pthread.h>
#else
#include <sys/utsname.h>
#endif
#endif

static char hxcpp_crash_dir[1024] = {0};
static char hxcpp_crash_app[256] = {0};
static char hxcpp_crash_info[8192] = {0};
static char hxcpp_crash_system[512] = {0};
static char hxcpp_crash_detail[1024] = {0};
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
   if (hxcpp_crash_system[0] != 0)
   {
      hxcpp_crash_write(file, "System: ");
      hxcpp_crash_write(file, hxcpp_crash_system);
      hxcpp_crash_write(file, "\\n");
   }
   hxcpp_crash_write(file, "Time: ");
   hxcpp_crash_write_number(file, (long long)time(NULL), 10, 0);
   hxcpp_crash_write(file, "\\nReason: ");
   hxcpp_crash_write(file, reason);
   hxcpp_crash_write(file, "\\n");
   if (hxcpp_crash_detail[0] != 0)
   {
      hxcpp_crash_write(file, "Detail: ");
      hxcpp_crash_write(file, hxcpp_crash_detail);
      hxcpp_crash_write(file, "\\n");
   }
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

static void hxcpp_crash_append(char* target, size_t capacity, const char* text)
{
   if (text == NULL) return;
   size_t length = strlen(target);
   while (*text != 0 && length + 1 < capacity) target[length++] = *text++;
   target[length] = 0;
}

#if defined(__APPLE__)
static bool hxcpp_crash_read(size_t address, void* target, size_t size)
{
   vm_size_t copied = 0;
   return vm_read_overwrite(mach_task_self(), (vm_address_t)address, (vm_size_t)size, (vm_address_t)target, &copied) == KERN_SUCCESS && copied == size;
}

static size_t hxcpp_crash_clean(size_t address)
{
#if defined(__arm64__)
   return address & 0x00007fffffffffffULL;
#else
   return address;
#endif
}

static int hxcpp_crash_walk(void* context, void** frames, int capacity)
{
   ucontext_t* state = (ucontext_t*)context;
   if (state == NULL || state->uc_mcontext == NULL) return 0;
   size_t pc = 0, fp = 0, lr = 0;
#if defined(__arm64__)
   pc = (size_t)arm_thread_state64_get_pc(state->uc_mcontext->__ss);
   fp = (size_t)arm_thread_state64_get_fp(state->uc_mcontext->__ss);
   lr = (size_t)arm_thread_state64_get_lr(state->uc_mcontext->__ss);
#elif defined(__x86_64__)
   pc = (size_t)state->uc_mcontext->__ss.__rip;
   fp = (size_t)state->uc_mcontext->__ss.__rbp;
#else
   return 0;
#endif
   int count = 0;
   pc = hxcpp_crash_clean(pc);
   lr = hxcpp_crash_clean(lr);
   if (pc != 0) frames[count++] = (void*)pc;
   size_t link[2] = { 0, 0 };
   bool first = true;
   while (count < capacity && fp != 0 && (fp & (sizeof(void*) - 1)) == 0 && hxcpp_crash_read(fp, link, sizeof(link)))
   {
      size_t address = hxcpp_crash_clean(link[1]);
      if (first && lr != 0 && lr != address && count < capacity) frames[count++] = (void*)lr;
      first = false;
      if (address == 0) break;
      if (count < capacity) frames[count++] = (void*)address;
      if (link[0] <= fp) break;
      fp = link[0];
   }
   if (first && lr != 0 && count < capacity) frames[count++] = (void*)lr;
   return count;
}

static void hxcpp_crash_write_registers(int file, void* context)
{
   ucontext_t* state = (ucontext_t*)context;
   if (state == NULL || state->uc_mcontext == NULL) return;
   hxcpp_crash_write(file, "\\nRegisters:\\n");
#if defined(__arm64__)
   for (int i = 0; i < 29; i++)
   {
      hxcpp_crash_write(file, i % 4 == 0 ? "  x" : " x");
      hxcpp_crash_write_number(file, i, 10, 0);
      hxcpp_crash_write(file, "=0x");
      hxcpp_crash_write_number(file, (long long)state->uc_mcontext->__ss.__x[i], 16, 0);
      if (i % 4 == 3) hxcpp_crash_write(file, "\\n");
   }
   hxcpp_crash_write(file, " sp=0x");
   hxcpp_crash_write_number(file, (long long)arm_thread_state64_get_sp(state->uc_mcontext->__ss), 16, 0);
   hxcpp_crash_write(file, " far=0x");
   hxcpp_crash_write_number(file, (long long)state->uc_mcontext->__es.__far, 16, 0);
   hxcpp_crash_write(file, " esr=0x");
   hxcpp_crash_write_number(file, (long long)state->uc_mcontext->__es.__esr, 16, 0);
#elif defined(__x86_64__)
   const char* names[] = { "rax", "rbx", "rcx", "rdx", "rdi", "rsi", "rbp", "rsp", "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15" };
   const unsigned long long* values = (const unsigned long long*)&state->uc_mcontext->__ss;
   for (int i = 0; i < 16; i++)
   {
      hxcpp_crash_write(file, i % 4 == 0 ? "  " : " ");
      hxcpp_crash_write(file, names[i]);
      hxcpp_crash_write(file, "=0x");
      hxcpp_crash_write_number(file, (long long)values[i], 16, 0);
      if (i % 4 == 3 && i < 15) hxcpp_crash_write(file, "\\n");
   }
#endif
   hxcpp_crash_write(file, "\\n");
}

static void hxcpp_crash_write_uuid(int file, const void* base)
{
   struct mach_header_64 header;
   if (!hxcpp_crash_read((size_t)base, &header, sizeof(header)) || header.magic != MH_MAGIC_64) return;
   size_t position = (size_t)base + sizeof(header);
   for (uint32_t i = 0; i < header.ncmds && i < 512; i++)
   {
      struct load_command command;
      if (!hxcpp_crash_read(position, &command, sizeof(command)) || command.cmdsize < sizeof(command)) return;
      if (command.cmd == LC_UUID)
      {
         struct uuid_command uuid;
         if (!hxcpp_crash_read(position, &uuid, sizeof(uuid))) return;
         for (int j = 0; j < 16; j++)
         {
            if (j == 4 || j == 6 || j == 8 || j == 10) hxcpp_crash_write(file, "-");
            hxcpp_crash_write_number(file, uuid.uuid[j], 16, 2);
         }
         return;
      }
      position += command.cmdsize;
   }
}

static void hxcpp_crash_write_images(int file, void** frames, int count)
{
   const void* seen[32];
   int images = 0;
   hxcpp_crash_write(file, "\\nBinary images:\\n");
   for (int i = 0; i < count && images < 32; i++)
   {
      Dl_info info;
      if (dladdr(frames[i], &info) == 0 || info.dli_fbase == NULL) continue;
      bool known = false;
      for (int j = 0; j < images; j++) known = known || seen[j] == info.dli_fbase;
      if (known) continue;
      seen[images++] = info.dli_fbase;
      const char* module = info.dli_fname != NULL ? strrchr(info.dli_fname, 47) : NULL;
      hxcpp_crash_write(file, "  0x");
      hxcpp_crash_write_number(file, (long long)(size_t)info.dli_fbase, 16, 0);
      hxcpp_crash_write(file, " ");
      hxcpp_crash_write(file, module != NULL ? module + 1 : (info.dli_fname != NULL ? info.dli_fname : "?"));
      hxcpp_crash_write(file, " <");
      hxcpp_crash_write_uuid(file, info.dli_fbase);
      hxcpp_crash_write(file, ">\\n");
   }
}

static void hxcpp_crash_append_sysctl(const char* name)
{
   char value[128] = {0};
   size_t size = sizeof(value) - 1;
   if (sysctlbyname(name, value, &size, NULL, 0) != 0) return;
   hxcpp_crash_append(hxcpp_crash_system, sizeof(hxcpp_crash_system), value);
}

typedef void* (*hxcpp_crash_objc_send)(void*, void*);
typedef void (*hxcpp_crash_objc_handler)(void*);
static hxcpp_crash_objc_handler hxcpp_crash_objc_previous = NULL;

static void hxcpp_crash_append_objc(void* object, const char* property)
{
   static hxcpp_crash_objc_send send = (hxcpp_crash_objc_send)dlsym(RTLD_DEFAULT, "objc_msgSend");
   static void* (*selector)(const char*) = (void* (*)(const char*))dlsym(RTLD_DEFAULT, "sel_registerName");
   if (send == NULL || selector == NULL || object == NULL) return;
   void* text = send(object, selector(property));
   if (text == NULL) return;
   hxcpp_crash_append(hxcpp_crash_detail, sizeof(hxcpp_crash_detail), (const char*)send(text, selector("UTF8String")));
}

static void hxcpp_crash_objc_exception(void* exception)
{
   hxcpp_crash_detail[0] = 0;
   hxcpp_crash_append_objc(exception, "name");
   hxcpp_crash_append(hxcpp_crash_detail, sizeof(hxcpp_crash_detail), ": ");
   hxcpp_crash_append_objc(exception, "reason");
   for (char* at = hxcpp_crash_detail; *at != 0; at++)
      if (*at == 10 || *at == 13) *at = 32;
   if (hxcpp_crash_objc_previous != NULL) hxcpp_crash_objc_previous(exception);
}

static void hxcpp_crash_install_objc()
{
   typedef void (*setter)(hxcpp_crash_objc_handler);
   typedef hxcpp_crash_objc_handler (*getter)();
   setter set = (setter)dlsym(RTLD_DEFAULT, "NSSetUncaughtExceptionHandler");
   getter get = (getter)dlsym(RTLD_DEFAULT, "NSGetUncaughtExceptionHandler");
   if (set == NULL) return;
   if (get != NULL) hxcpp_crash_objc_previous = get();
   set(hxcpp_crash_objc_exception);
}
#endif

static void hxcpp_crash_describe_system()
{
   hxcpp_crash_system[0] = 0;
   const size_t capacity = sizeof(hxcpp_crash_system);
#if defined(__APPLE__)
#if TARGET_OS_OSX
   hxcpp_crash_append(hxcpp_crash_system, capacity, "macOS ");
#elif TARGET_OS_TV
   hxcpp_crash_append(hxcpp_crash_system, capacity, "tvOS ");
#else
   hxcpp_crash_append(hxcpp_crash_system, capacity, "iOS ");
#endif
   hxcpp_crash_append_sysctl("kern.osproductversion");
   hxcpp_crash_append(hxcpp_crash_system, capacity, " (");
   hxcpp_crash_append_sysctl("kern.osversion");
   hxcpp_crash_append(hxcpp_crash_system, capacity, "), ");
#if TARGET_OS_OSX
   hxcpp_crash_append_sysctl("hw.model");
   hxcpp_crash_append(hxcpp_crash_system, capacity, ", ");
   hxcpp_crash_append_sysctl("machdep.cpu.brand_string");
#else
   hxcpp_crash_append_sysctl("hw.machine");
#endif
#else
   struct utsname name;
   if (uname(&name) != 0) return;
   hxcpp_crash_append(hxcpp_crash_system, capacity, name.sysname);
   hxcpp_crash_append(hxcpp_crash_system, capacity, " ");
   hxcpp_crash_append(hxcpp_crash_system, capacity, name.release);
#endif
#if defined(__arm64__) || defined(__aarch64__)
   hxcpp_crash_append(hxcpp_crash_system, capacity, ", arm64");
#elif defined(__x86_64__)
   hxcpp_crash_append(hxcpp_crash_system, capacity, ", x86_64");
#elif defined(__arm__)
   hxcpp_crash_append(hxcpp_crash_system, capacity, ", armv7");
#elif defined(__i386__)
   hxcpp_crash_append(hxcpp_crash_system, capacity, ", x86");
#endif
}

static void hxcpp_crash_signal(int signal, siginfo_t* info, void* context)
{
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
#elif defined(__APPLE__)
         count = hxcpp_crash_walk(context, frames, 64);
         if (count < 2)
         {
            int extra = backtrace(frames + count, 64 - count);
            if (extra > 0) count += extra;
         }
#elif defined(HXCPP_CRASH_EXECINFO)
         count = backtrace(frames, 64);
#endif
         for (int i = 0; i < count; i++) hxcpp_crash_write_frame(file, frames[i]);
#if defined(__APPLE__)
         hxcpp_crash_write_registers(file, context);
         hxcpp_crash_write_images(file, frames, count);
#endif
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
   hxcpp_crash_describe_system();
#if defined(__APPLE__)
   hxcpp_crash_install_objc();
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
