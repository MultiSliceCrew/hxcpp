package hxcpp;

#if cpp
@:cppFileCode('
#if defined(_WIN32)
#include <windows.h>
#elif defined(__APPLE__)
#include <pthread.h>
#include <sys/sysctl.h>
#include <mach/mach.h>
#include <mach/thread_act.h>
#include <time.h>
#include <unistd.h>
#else
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <sched.h>
#include <pthread.h>
#include <time.h>
#include <unistd.h>
#include <stdio.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#endif

static int hxcpp_cpu_count()
{
#if defined(_WIN32)
   SYSTEM_INFO info;
   GetSystemInfo(&info);
   return (int)info.dwNumberOfProcessors;
#else
   long count = sysconf(_SC_NPROCESSORS_CONF);
   return count > 0 ? (int)count : 1;
#endif
}

static int hxcpp_cpu_online()
{
#if defined(_WIN32)
   return hxcpp_cpu_count();
#else
   long count = sysconf(_SC_NPROCESSORS_ONLN);
   return count > 0 ? (int)count : 1;
#endif
}

static int hxcpp_cpu_max_freq(int core)
{
#if defined(_WIN32) || defined(__APPLE__)
   return 0;
#else
   char path[128];
   snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cpufreq/cpuinfo_max_freq", core);
   FILE *file = fopen(path, "r");
   if (!file) return 0;
   int value = 0;
   if (fscanf(file, "%d", &value) != 1) value = 0;
   fclose(file);
   return value;
#endif
}

static int hxcpp_cpu_cur_freq(int core)
{
#if defined(_WIN32) || defined(__APPLE__)
   return 0;
#else
   char path[128];
   snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cpufreq/scaling_cur_freq", core);
   FILE *file = fopen(path, "r");
   if (!file) return 0;
   int value = 0;
   if (fscanf(file, "%d", &value) != 1) value = 0;
   fclose(file);
   return value;
#endif
}

static bool hxcpp_cpu_pin(int mask0, int mask1)
{
#if defined(_WIN32)
   DWORD_PTR mask = (DWORD_PTR)(unsigned int)mask0;
   if (sizeof(DWORD_PTR) > 4) mask |= ((DWORD_PTR)(unsigned int)mask1) << 32;
   if (mask == 0) return false;
   return SetThreadAffinityMask(GetCurrentThread(), mask) != 0;
#elif defined(__APPLE__)
   return false;
#else
   cpu_set_t set;
   CPU_ZERO(&set);
   for (int i = 0; i < 32; i++)
   {
      if (mask0 & (1u << i)) CPU_SET(i, &set);
      if (mask1 & (1u << i)) CPU_SET(i + 32, &set);
   }
   if (CPU_COUNT(&set) == 0) return false;
   return sched_setaffinity(0, sizeof(set), &set) == 0;
#endif
}

static int hxcpp_cpu_current()
{
#if defined(_WIN32)
   return (int)GetCurrentProcessorNumber();
#elif defined(__APPLE__)
   return -1;
#else
   return sched_getcpu();
#endif
}

static double hxcpp_cpu_thread_time()
{
#if defined(_WIN32)
   FILETIME created, exited, kernel, user;
   if (!GetThreadTimes(GetCurrentThread(), &created, &exited, &kernel, &user)) return 0;
   ULARGE_INTEGER k, u;
   k.LowPart = kernel.dwLowDateTime; k.HighPart = kernel.dwHighDateTime;
   u.LowPart = user.dwLowDateTime; u.HighPart = user.dwHighDateTime;
   return (double)(k.QuadPart + u.QuadPart) / 10000000.0;
#elif defined(__APPLE__)
   mach_port_t thread = mach_thread_self();
   thread_basic_info_data_t info;
   mach_msg_type_number_t count = THREAD_BASIC_INFO_COUNT;
   kern_return_t result = thread_info(thread, THREAD_BASIC_INFO, (thread_info_t)&info, &count);
   mach_port_deallocate(mach_task_self(), thread);
   if (result != KERN_SUCCESS) return 0;
   return info.user_time.seconds + info.user_time.microseconds / 1000000.0 + info.system_time.seconds + info.system_time.microseconds / 1000000.0;
#else
   struct timespec spec;
   if (clock_gettime(CLOCK_THREAD_CPUTIME_ID, &spec) != 0) return 0;
   return spec.tv_sec + spec.tv_nsec / 1000000000.0;
#endif
}

static double hxcpp_cpu_process_time()
{
#if defined(_WIN32)
   FILETIME created, exited, kernel, user;
   if (!GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user)) return 0;
   ULARGE_INTEGER k, u;
   k.LowPart = kernel.dwLowDateTime; k.HighPart = kernel.dwHighDateTime;
   u.LowPart = user.dwLowDateTime; u.HighPart = user.dwHighDateTime;
   return (double)(k.QuadPart + u.QuadPart) / 10000000.0;
#else
   struct timespec spec;
   if (clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &spec) != 0) return 0;
   return spec.tv_sec + spec.tv_nsec / 1000000000.0;
#endif
}

static bool hxcpp_cpu_set_name(const char *name)
{
#if defined(_WIN32)
   return false;
#elif defined(__APPLE__)
   return pthread_setname_np(name) == 0;
#else
   char shortName[16];
   int i = 0;
   for (; i < 15 && name[i]; i++) shortName[i] = name[i];
   shortName[i] = 0;
   return pthread_setname_np(pthread_self(), shortName) == 0;
#endif
}

static bool hxcpp_cpu_set_nice(int value)
{
#if defined(_WIN32)
   int priority = value <= -10 ? THREAD_PRIORITY_HIGHEST : value < 0 ? THREAD_PRIORITY_ABOVE_NORMAL : value == 0 ? THREAD_PRIORITY_NORMAL : value < 10 ? THREAD_PRIORITY_BELOW_NORMAL : THREAD_PRIORITY_LOWEST;
   return SetThreadPriority(GetCurrentThread(), priority) != 0;
#elif defined(__APPLE__)
   return false;
#else
   return setpriority(PRIO_PROCESS, (id_t)syscall(SYS_gettid), value) == 0;
#endif
}

static int hxcpp_cpu_get_nice()
{
#if defined(_WIN32) || defined(__APPLE__)
   return 0;
#else
   return getpriority(PRIO_PROCESS, (id_t)syscall(SYS_gettid));
#endif
}
')
class Cpu
{
   public static var cores(get, never):Int;
   public static var onlineCores(get, never):Int;
   public static var currentCore(get, never):Int;
   public static var threadTime(get, never):Float;
   public static var processTime(get, never):Float;
   public static var nice(get, never):Int;

   public static function maxFrequency(core:Int):Int
   {
      return untyped __cpp__('hxcpp_cpu_max_freq({0})', core);
   }

   public static function currentFrequency(core:Int):Int
   {
      return untyped __cpp__('hxcpp_cpu_cur_freq({0})', core);
   }

   public static function frequencies():Array<Int>
   {
      return [for (core in 0...cores) maxFrequency(core)];
   }

   public static function fastCores():Array<Int>
   {
      var all = frequencies();
      var best = 0;
      for (value in all)
         if (value > best) best = value;
      if (best <= 0) return [for (core in 0...cores) core];
      var result:Array<Int> = [];
      for (core in 0...all.length)
         if (all[core] >= best * 0.9) result.push(core);
      return result;
   }

   public static function performanceCores():Array<Int>
   {
      var all = frequencies();
      var low = 0;
      for (value in all)
         if (value > 0 && (low == 0 || value < low)) low = value;
      if (low <= 0) return [for (core in 0...cores) core];
      var result:Array<Int> = [];
      for (core in 0...all.length)
         if (all[core] > low) result.push(core);
      return result.length > 0 ? result : [for (core in 0...cores) core];
   }

   public static function isHeterogeneous():Bool
   {
      var all = frequencies();
      var low = 0;
      var high = 0;
      for (value in all)
      {
         if (value <= 0) continue;
         if (low == 0 || value < low) low = value;
         if (value > high) high = value;
      }
      return low > 0 && high > low;
   }

   public static function pinCurrentThread(coreList:Array<Int>):Bool
   {
      if (coreList == null || coreList.length == 0) return false;
      var low = 0;
      var high = 0;
      for (core in coreList)
      {
         if (core < 0 || core >= 64) continue;
         if (core < 32) low |= 1 << core;
         else high |= 1 << (core - 32);
      }
      return untyped __cpp__('hxcpp_cpu_pin({0}, {1})', low, high);
   }

   public static function pinToFastCores():Bool
   {
      return isHeterogeneous() && pinCurrentThread(performanceCores());
   }

   public static function unpin():Bool
   {
      return pinCurrentThread([for (core in 0...cores) core]);
   }

   public static function setThreadName(name:String):Bool
   {
      if (name == null) return false;
      return untyped __cpp__('hxcpp_cpu_set_name({0}.utf8_str())', name);
   }

   public static function setNice(value:Int):Bool
   {
      return untyped __cpp__('hxcpp_cpu_set_nice({0})', value);
   }

   public static function report():String
   {
      var all = frequencies();
      var mhz = [for (value in all) value > 0 ? Std.string(Math.round(value / 1000)) : "?"];
      return 'cpu: $onlineCores/$cores cores, max MHz [${mhz.join(", ")}], ' + (isHeterogeneous() ? 'fast cores ${performanceCores().join(",")}' : 'all cores alike')
         + ', on core $currentCore, nice $nice, thread ${Math.round(threadTime * 10) / 10}s, process ${Math.round(processTime * 10) / 10}s';
   }

   static function get_cores():Int
   {
      return untyped __cpp__('hxcpp_cpu_count()');
   }

   static function get_onlineCores():Int
   {
      return untyped __cpp__('hxcpp_cpu_online()');
   }

   static function get_currentCore():Int
   {
      return untyped __cpp__('hxcpp_cpu_current()');
   }

   static function get_threadTime():Float
   {
      return untyped __cpp__('hxcpp_cpu_thread_time()');
   }

   static function get_processTime():Float
   {
      return untyped __cpp__('hxcpp_cpu_process_time()');
   }

   static function get_nice():Int
   {
      return untyped __cpp__('hxcpp_cpu_get_nice()');
   }
}

class CpuLoad
{
   public var load(default, null):Float = 0;
   public var average(default, null):Float = 0;
   public var peak(default, null):Float = 0;

   var lastCpu:Float;
   var lastWall:Float;
   var samples:Int = 0;

   public function new()
   {
      reset();
   }

   public function reset():Void
   {
      lastCpu = Cpu.threadTime;
      lastWall = haxe.Timer.stamp();
      load = 0;
      average = 0;
      peak = 0;
      samples = 0;
   }

   public function sample():Float
   {
      var cpu = Cpu.threadTime;
      var wall = haxe.Timer.stamp();
      var spent = wall - lastWall;
      if (spent > 0)
      {
         load = Math.min(1, Math.max(0, (cpu - lastCpu) / spent));
         samples++;
         average += (load - average) / Math.min(samples, 60);
         if (load > peak) peak = load;
      }
      lastCpu = cpu;
      lastWall = wall;
      return load;
   }
}
#end
