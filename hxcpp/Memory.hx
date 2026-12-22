package hxcpp;

enum abstract MemoryPressure(Int) to Int
{
   var Normal = 0;
   var Moderate = 1;
   var Critical = 2;
}

#if cpp
@:cppFileCode('
#if defined(_WIN32)
#include <windows.h>
#include <psapi.h>
#if defined(_MSC_VER)
#pragma comment(lib, "psapi.lib")
#endif
#elif defined(__APPLE__)
#include <TargetConditionals.h>
#include <malloc/malloc.h>
#include <mach/mach.h>
#include <sys/sysctl.h>
#include <sys/resource.h>
#include <sys/qos.h>
#include <dispatch/dispatch.h>
#include <time.h>
#include <unistd.h>
#include <atomic>
#if defined(__has_include)
#if __has_include(<os/proc.h>)
#include <os/proc.h>
#define HXCPP_MEM_HAS_OS_PROC 1
#endif
#endif
#else
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <sys/resource.h>
#if defined(__ANDROID__)
#include <dlfcn.h>
#elif defined(__GLIBC__)
#include <malloc.h>
#endif
#endif

#if defined(__APPLE__)
static std::atomic<int> hxcpp_mem_signal(0);
static std::atomic<long long> hxcpp_mem_signal_time(0);

static long long hxcpp_mem_seconds()
{
   struct timespec spec;
   if (clock_gettime(CLOCK_MONOTONIC, &spec) != 0) return 0;
   return (long long)spec.tv_sec;
}

static void hxcpp_mem_signal_event(void *context)
{
   unsigned long flags = (unsigned long)dispatch_source_get_data(*(dispatch_source_t *)context);
   hxcpp_mem_signal_time = hxcpp_mem_seconds();
   hxcpp_mem_signal = (flags & DISPATCH_MEMORYPRESSURE_CRITICAL) ? 2 : (flags & DISPATCH_MEMORYPRESSURE_WARN) ? 1 : 0;
}

static void hxcpp_mem_watch()
{
   static dispatch_source_t source = NULL;
   static std::atomic<int> started(0);
   if (started.exchange(1) != 0) return;
   source = dispatch_source_create(DISPATCH_SOURCE_TYPE_MEMORYPRESSURE, 0,
      DISPATCH_MEMORYPRESSURE_NORMAL | DISPATCH_MEMORYPRESSURE_WARN | DISPATCH_MEMORYPRESSURE_CRITICAL,
      dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
   if (source == NULL) return;
   dispatch_set_context(source, (void *)&source);
   dispatch_source_set_event_handler_f(source, hxcpp_mem_signal_event);
   dispatch_resume(source);
}
#endif

static int hxcpp_mem_system_level(double hold)
{
#if defined(__APPLE__)
   hxcpp_mem_watch();
#if TARGET_OS_OSX
   int level = 0;
   size_t size = sizeof(level);
   if (sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, NULL, 0) == 0 && level > 0)
      return level >= 4 ? 2 : level >= 2 ? 1 : 0;
   return hxcpp_mem_signal_time.load() > 0 ? hxcpp_mem_signal.load() : -1;
#else
   int signal = hxcpp_mem_signal.load();
   if (signal > 0 && (double)(hxcpp_mem_seconds() - hxcpp_mem_signal_time.load()) > hold) return 0;
   return signal;
#endif
#else
   return -1;
#endif
}

static double hxcpp_mem_compressed()
{
#if defined(__APPLE__)
   task_vm_info_data_t info;
   mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
   if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
   return (double)info.compressed;
#else
   return 0;
#endif
}

static double hxcpp_mem_limit()
{
#if defined(__APPLE__) && defined(HXCPP_MEM_HAS_OS_PROC) && (TARGET_OS_IPHONE || TARGET_OS_TV)
   if (__builtin_available(iOS 13.0, tvOS 13.0, *))
   {
      double left = (double)os_proc_available_memory();
      if (left <= 0) return 0;
      task_vm_info_data_t info;
      mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
      if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
      return left + (double)info.phys_footprint;
   }
#endif
   return 0;
}

static bool hxcpp_mem_trim()
{
#if defined(_WIN32)
   HANDLE heaps[64];
   DWORD count = GetProcessHeaps(64, heaps);
   if (count > 64) count = 64;
   for (DWORD i = 0; i < count; i++) HeapCompact(heaps[i], 0);
   return count > 0;
#elif defined(__APPLE__)
   malloc_zone_pressure_relief(NULL, 0);
   return true;
#elif defined(__ANDROID__)
   typedef int (*mallopt_t)(int, int);
   static mallopt_t purge = (mallopt_t)dlsym(RTLD_DEFAULT, "mallopt");
   if (!purge) return false;
   if (purge(-104, 0) == 1) return true;
   return purge(-101, 0) == 1;
#elif defined(__GLIBC__)
   malloc_trim(0);
   return true;
#else
   return false;
#endif
}

static double hxcpp_mem_resident()
{
#if defined(_WIN32)
   PROCESS_MEMORY_COUNTERS counters;
   if (!GetProcessMemoryInfo(GetCurrentProcess(), &counters, sizeof(counters))) return 0;
   return (double)counters.WorkingSetSize;
#elif defined(__APPLE__)
   task_vm_info_data_t info;
   mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
   if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS)
      return (double)info.phys_footprint;
   mach_task_basic_info_data_t basic;
   count = MACH_TASK_BASIC_INFO_COUNT;
   if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&basic, &count) != KERN_SUCCESS) return 0;
   return (double)basic.resident_size;
#else
   FILE *file = fopen("/proc/self/statm", "r");
   if (!file) return 0;
   long pages = 0, resident = 0;
   int read = fscanf(file, "%ld %ld", &pages, &resident);
   fclose(file);
   if (read != 2) return 0;
   return (double)resident * (double)sysconf(_SC_PAGESIZE);
#endif
}

static double hxcpp_mem_peak()
{
#if defined(_WIN32)
   PROCESS_MEMORY_COUNTERS counters;
   if (!GetProcessMemoryInfo(GetCurrentProcess(), &counters, sizeof(counters))) return 0;
   return (double)counters.PeakWorkingSetSize;
#else
   struct rusage usage;
   if (getrusage(RUSAGE_SELF, &usage) != 0) return 0;
#if defined(__APPLE__)
   return (double)usage.ru_maxrss;
#else
   return (double)usage.ru_maxrss * 1024.0;
#endif
#endif
}

static double hxcpp_mem_virtual()
{
#if defined(_WIN32)
   PROCESS_MEMORY_COUNTERS_EX counters;
   if (!GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&counters, sizeof(counters))) return 0;
   return (double)counters.PrivateUsage;
#elif defined(__APPLE__)
   mach_task_basic_info_data_t basic;
   mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
   if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&basic, &count) != KERN_SUCCESS) return 0;
   return (double)basic.virtual_size;
#else
   FILE *file = fopen("/proc/self/statm", "r");
   if (!file) return 0;
   long pages = 0;
   int read = fscanf(file, "%ld", &pages);
   fclose(file);
   if (read != 1) return 0;
   return (double)pages * (double)sysconf(_SC_PAGESIZE);
#endif
}

#if !defined(_WIN32) && !defined(__APPLE__)
static double hxcpp_mem_meminfo(const char *key)
{
   FILE *file = fopen("/proc/meminfo", "r");
   if (!file) return -1;
   char line[256];
   size_t length = strlen(key);
   double result = -1;
   while (fgets(line, sizeof(line), file))
   {
      if (strncmp(line, key, length) == 0 && line[length] == \':\')
      {
         long value = 0;
         if (sscanf(line + length + 1, "%ld", &value) == 1) result = (double)value * 1024.0;
         break;
      }
   }
   fclose(file);
   return result;
}
#endif

static double hxcpp_mem_system_total()
{
#if defined(_WIN32)
   MEMORYSTATUSEX status;
   status.dwLength = sizeof(status);
   if (!GlobalMemoryStatusEx(&status)) return 0;
   return (double)status.ullTotalPhys;
#elif defined(__APPLE__)
   unsigned long long total = 0;
   size_t size = sizeof(total);
   if (sysctlbyname("hw.memsize", &total, &size, NULL, 0) != 0) return 0;
   return (double)total;
#else
   double value = hxcpp_mem_meminfo("MemTotal");
   if (value >= 0) return value;
   return (double)sysconf(_SC_PHYS_PAGES) * (double)sysconf(_SC_PAGESIZE);
#endif
}

static double hxcpp_mem_system_available()
{
#if defined(_WIN32)
   MEMORYSTATUSEX status;
   status.dwLength = sizeof(status);
   if (!GlobalMemoryStatusEx(&status)) return 0;
   return (double)status.ullAvailPhys;
#elif defined(__APPLE__)
#if defined(HXCPP_MEM_HAS_OS_PROC) && (TARGET_OS_IPHONE || TARGET_OS_TV)
   if (__builtin_available(iOS 13.0, tvOS 13.0, *))
      return (double)os_proc_available_memory();
#endif
   vm_size_t page = 0;
   host_page_size(mach_host_self(), &page);
   vm_statistics64_data_t stats;
   mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
   if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&stats, &count) != KERN_SUCCESS) return 0;
   return (double)(stats.free_count + stats.inactive_count + stats.purgeable_count) * (double)page;
#else
   double value = hxcpp_mem_meminfo("MemAvailable");
   if (value >= 0) return value;
   double free = hxcpp_mem_meminfo("MemFree");
   double cached = hxcpp_mem_meminfo("Cached");
   return (free > 0 ? free : 0) + (cached > 0 ? cached : 0);
#endif
}
')
#end
/**
   Process and device memory in bytes, read from the operating system.
   Values are 0 when the platform can not report them.
**/
class Memory
{
   /**
      Physical memory used by this process. On Apple platforms this is the footprint the system uses to kill apps.
   **/
   public static var resident(get, never):Float;

   /**
      Highest resident memory reached so far.
   **/
   public static var peak(get, never):Float;

   /**
      Virtual or committed memory of this process.
   **/
   public static var virtual(get, never):Float;

   public static var systemTotal(get, never):Float;

   /**
      Memory the system can still give. On iOS 13 and newer this is how much this app may still use before it is killed.
   **/
   public static var systemAvailable(get, never):Float;

   /**
      Fraction of free system memory where pressure becomes moderate.
   **/
   public static var moderateRatio:Float = 0.15;

   /**
      Fraction of free system memory where pressure becomes critical.
   **/
   public static var criticalRatio:Float = 0.07;

   public static var pressure(get, never):MemoryPressure;

   public static var compressed(get, never):Float;

   public static var processLimit(get, never):Float;

   public static var signalHold:Float = 20;

   static var lastPressure:MemoryPressure = Normal;
   static var listeners:Array<MemoryPressure->Void> = [];

   /**
      Calls `listener` when `poll` sees the pressure level change.
   **/
   public static function onPressure(listener:MemoryPressure->Void):Void
   {
      if (listeners.indexOf(listener) < 0) listeners.push(listener);
   }

   public static function offPressure(listener:MemoryPressure->Void):Void
   {
      listeners.remove(listener);
   }

   /**
      Checks the pressure level and tells listeners when it changed. Call it every second or so.
   **/
   public static function poll():MemoryPressure
   {
      final current = pressure;
      if (current != lastPressure)
      {
         lastPressure = current;
         for (listener in listeners.copy()) listener(current);
      }
      return current;
   }

   /**
      True when `bytes` more could be used while keeping pressure below critical.
   **/
   public static function canAfford(bytes:Float):Bool
   {
      final limit = processLimit;
      final total = limit > 0 ? limit : systemTotal;
      final available = systemAvailable;
      if (total <= 0 || available <= 0) return true;
      return available - bytes > total * criticalRatio;
   }

   /**
      Gives memory that native code already freed back to the system. The allocator keeps freed blocks, such as the
      pixels of images that were only needed for the upload, so the process looks bigger than it is and is killed
      sooner in the background. It takes a few milliseconds, so call it after loading and not during gameplay.
      Collect first, `GcControl.loading()` does both.
      Returns false where the platform has no such call.
   **/
   public static function trim():Bool
   {
      #if cpp
      return untyped __cpp__('hxcpp_mem_trim()');
      #else
      return false;
      #end
   }

   public static function format(bytes:Float):String
   {
      final units = ["B", "KB", "MB", "GB", "TB"];
      var value = bytes;
      var unit = 0;
      while (Math.abs(value) >= 1024 && unit < units.length - 1)
      {
         value /= 1024;
         unit++;
      }
      return unit == 0 ? '${Std.int(value)} B' : '${Math.round(value * 10) / 10} ${units[unit]}';
   }

   public static function report():String
   {
      final names = ["normal", "moderate", "critical"];
      return 'Memory: resident ${format(resident)}, peak ${format(peak)}, virtual ${format(virtual)}, '
         + 'system ${format(systemAvailable)} free of ${format(systemTotal)}, pressure ${names[pressure]}';
   }

   static function get_resident():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_mem_resident()');
      #else
      return 0;
      #end
   }

   static function get_peak():Float
   {
      #if cpp
      final value:Float = untyped __cpp__('hxcpp_mem_peak()');
      final now = get_resident();
      return value > now ? value : now;
      #else
      return 0;
      #end
   }

   static function get_virtual():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_mem_virtual()');
      #else
      return 0;
      #end
   }

   static function get_systemTotal():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_mem_system_total()');
      #else
      return 0;
      #end
   }

   static function get_systemAvailable():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_mem_system_available()');
      #else
      return 0;
      #end
   }

   static function get_compressed():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_mem_compressed()');
      #else
      return 0;
      #end
   }

   static function get_processLimit():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_mem_limit()');
      #else
      return 0;
      #end
   }

   static function get_pressure():MemoryPressure
   {
      #if cpp
      final system:Int = untyped __cpp__('hxcpp_mem_system_level({0})', signalHold);
      #else
      final system:Int = -1;
      #end
      #if (mac || macos)
      if (system >= 0) return cast system;
      #end
      final limit = processLimit;
      final total = limit > 0 ? limit : systemTotal;
      final available = systemAvailable;
      if (total <= 0 || available <= 0) return cast (system > 0 ? system : 0);
      final ratio = available / total;
      final measured:Int = ratio <= criticalRatio ? Critical : ratio <= moderateRatio ? Moderate : Normal;
      return cast (measured > system ? measured : system);
   }
}
