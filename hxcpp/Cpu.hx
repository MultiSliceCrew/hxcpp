package hxcpp;

enum abstract ThreadQos(Int) to Int
{
   var UserInteractive = 4;
   var UserInitiated = 3;
   var Normal = 2;
   var Utility = 1;
   var Background = 0;
}

/**
   What a thread is for, to choose where and when the system runs it.
**/
enum abstract ThreadRole(Int) to Int
{
   /**
      The thread that makes the frames. It goes first and stays on the fast cores.
   **/
   var Main = 0;

   /**
      A thread that a frame waits for, like the ones that mix sound.
   **/
   var FrameHelper = 1;

   /**
      A thread that does work someone is waiting for, like a loading screen.
   **/
   var Worker = 2;

   /**
      A thread that must not be noticed. It leaves the fastest cores to the main thread and saves battery.
   **/
   var Background = 3;
}

#if cpp
@:cppFileCode('
#if defined(_WIN32)
#include <windows.h>
#elif defined(__APPLE__)
#include <pthread.h>
#include <sys/sysctl.h>
#include <sys/qos.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <mach/thread_act.h>
#include <mach/thread_policy.h>
#include <stdio.h>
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

#if defined(__APPLE__)
static int hxcpp_cpu_sysctl(const char *name)
{
   int value = 0;
   size_t size = sizeof(value);
   if (sysctlbyname(name, &value, &size, NULL, 0) != 0) return 0;
   return value;
}
#endif

static int hxcpp_cpu_level_count(int level)
{
#if defined(__APPLE__)
   static int levels = -1;
   if (levels < 0) levels = hxcpp_cpu_sysctl("hw.nperflevels");
   if (levels < 2) return level == 0 ? hxcpp_cpu_count() : 0;
   if (level == 0) return hxcpp_cpu_sysctl("hw.perflevel0.logicalcpu");
   int total = 0;
   char name[40];
   for (int i = 1; i < levels && i < 8; i++)
   {
      snprintf(name, sizeof(name), "hw.perflevel%d.logicalcpu", i);
      total += hxcpp_cpu_sysctl(name);
   }
   return total;
#else
   return -1;
#endif
}

static int hxcpp_cpu_max_freq(int core)
{
#if defined(__APPLE__)
   long long value = 0;
   size_t size = sizeof(value);
   if (sysctlbyname("hw.cpufrequency_max", &value, &size, NULL, 0) != 0) return 0;
   return (int)(value / 1000);
#elif defined(_WIN32)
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
   if (__builtin_available(macOS 11.0, iOS 14.2, tvOS 14.2, watchOS 7.1, *))
   {
      size_t core = 0;
      if (pthread_cpu_number_np(&core) == 0) return (int)core;
   }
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

static bool hxcpp_cpu_set_qos(int level, int relative)
{
#if defined(__APPLE__)
   qos_class_t value = level >= 4 ? QOS_CLASS_USER_INTERACTIVE : level == 3 ? QOS_CLASS_USER_INITIATED : level == 2 ? QOS_CLASS_DEFAULT : level == 1 ? QOS_CLASS_UTILITY : QOS_CLASS_BACKGROUND;
   if (relative > 0) relative = 0;
   if (relative < QOS_MIN_RELATIVE_PRIORITY) relative = QOS_MIN_RELATIVE_PRIORITY;
   return pthread_set_qos_class_self_np(value, relative) == 0;
#elif defined(_WIN32)
   int priority = level >= 4 ? THREAD_PRIORITY_HIGHEST : level == 3 ? THREAD_PRIORITY_ABOVE_NORMAL : level == 2 ? THREAD_PRIORITY_NORMAL : level == 1 ? THREAD_PRIORITY_BELOW_NORMAL : THREAD_PRIORITY_LOWEST;
   return SetThreadPriority(GetCurrentThread(), priority) != 0;
#else
   int value = level >= 4 ? -10 : level == 3 ? -4 : level == 2 ? 0 : level == 1 ? 5 : 15;
   return setpriority(PRIO_PROCESS, (id_t)syscall(SYS_gettid), value) == 0;
#endif
}

static int hxcpp_cpu_get_qos()
{
#if defined(__APPLE__)
   qos_class_t value = qos_class_self();
   return value >= QOS_CLASS_USER_INTERACTIVE ? 4 : value >= QOS_CLASS_USER_INITIATED ? 3 : value >= QOS_CLASS_DEFAULT ? 2 : value >= QOS_CLASS_UTILITY ? 1 : value >= QOS_CLASS_BACKGROUND ? 0 : 2;
#elif defined(_WIN32)
   int value = GetThreadPriority(GetCurrentThread());
   return value >= THREAD_PRIORITY_HIGHEST ? 4 : value >= THREAD_PRIORITY_ABOVE_NORMAL ? 3 : value >= THREAD_PRIORITY_NORMAL ? 2 : value >= THREAD_PRIORITY_BELOW_NORMAL ? 1 : 0;
#else
   int value = getpriority(PRIO_PROCESS, (id_t)syscall(SYS_gettid));
   return value <= -10 ? 4 : value < 0 ? 3 : value == 0 ? 2 : value < 15 ? 1 : 0;
#endif
}

static bool hxcpp_cpu_set_realtime(double period, double computation, double limit)
{
#if defined(__APPLE__)
   mach_timebase_info_data_t base;
   if (mach_timebase_info(&base) != KERN_SUCCESS || base.numer == 0) return false;
   double ticks = 1000000.0 * (double)base.denom / (double)base.numer;
   thread_port_t thread = pthread_mach_thread_np(pthread_self());
   if (period <= 0)
   {
      thread_standard_policy_data_t standard;
      standard.no_data = 0;
      return thread_policy_set(thread, THREAD_STANDARD_POLICY, (thread_policy_t)&standard, THREAD_STANDARD_POLICY_COUNT) == KERN_SUCCESS;
   }
   if (computation <= 0 || limit < computation) return false;
   thread_time_constraint_policy_data_t policy;
   policy.period = (uint32_t)(period * ticks);
   policy.computation = (uint32_t)(computation * ticks);
   policy.constraint = (uint32_t)(limit * ticks);
   policy.preemptible = 1;
   return thread_policy_set(thread, THREAD_TIME_CONSTRAINT_POLICY, (thread_policy_t)&policy, THREAD_TIME_CONSTRAINT_POLICY_COUNT) == KERN_SUCCESS;
#else
   return false;
#endif
}

static int hxcpp_cpu_capacity(int core)
{
#if defined(__APPLE__) || defined(_WIN32)
   return 0;
#else
   char path[128];
   snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cpu_capacity", core);
   FILE *file = fopen(path, "r");
   if (!file) return 0;
   int value = 0;
   if (fscanf(file, "%d", &value) != 1) value = 0;
   fclose(file);
   return value;
#endif
}

static int hxcpp_cpu_limit_freq(int core)
{
#if defined(_WIN32) || defined(__APPLE__)
   return 0;
#else
   char path[128];
   snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cpufreq/scaling_max_freq", core);
   FILE *file = fopen(path, "r");
   if (!file) return 0;
   int value = 0;
   if (fscanf(file, "%d", &value) != 1) value = 0;
   fclose(file);
   return value;
#endif
}

static bool hxcpp_cpu_save_power(int mode)
{
#if defined(_WIN32) && !defined(HX_WINRT)
   struct ThrottlingState { ULONG version; ULONG controlMask; ULONG stateMask; };
   typedef BOOL (WINAPI *SetInformation)(HANDLE, int, LPVOID, DWORD);
   static SetInformation setInformation = (SetInformation)(void *)GetProcAddress(GetModuleHandleA("kernel32.dll"), "SetThreadInformation");
   if (!setInformation) return false;
   ThrottlingState state;
   state.version = 1;
   state.controlMask = mode < 0 ? 0 : 1;
   state.stateMask = mode > 0 ? 1 : 0;
   return setInformation(GetCurrentThread(), 3, &state, sizeof(state)) != 0;
#else
   return false;
#endif
}

static bool hxcpp_cpu_set_nice(int value)
{
#if defined(_WIN32)
   int priority = value <= -10 ? THREAD_PRIORITY_HIGHEST : value < 0 ? THREAD_PRIORITY_ABOVE_NORMAL : value == 0 ? THREAD_PRIORITY_NORMAL : value < 10 ? THREAD_PRIORITY_BELOW_NORMAL : THREAD_PRIORITY_LOWEST;
   return SetThreadPriority(GetCurrentThread(), priority) != 0;
#elif defined(__APPLE__)
   return hxcpp_cpu_set_qos(value <= -10 ? 4 : value < 0 ? 3 : value == 0 ? 2 : value < 15 ? 1 : 0, 0);
#else
   return setpriority(PRIO_PROCESS, (id_t)syscall(SYS_gettid), value) == 0;
#endif
}

static int hxcpp_cpu_get_nice()
{
#if defined(_WIN32)
   return 0;
#elif defined(__APPLE__)
   int level = hxcpp_cpu_get_qos();
   return level == 4 ? -10 : level == 3 ? -4 : level == 2 ? 0 : level == 1 ? 5 : 15;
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
   public static var qos(get, never):ThreadQos;
   public static var performanceCoreCount(get, never):Int;
   public static var efficiencyCoreCount(get, never):Int;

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
      var efficiency:Int = untyped __cpp__('hxcpp_cpu_level_count(1)');
      if (efficiency >= 0) return efficiency > 0;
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

   /**
      How strong each core is compared to the best one, from 0 to 1. Cores that run at the same speed but do less work in it
      count as weaker when the system tells it.
   **/
   public static function strengths():Array<Float>
   {
      var values:Array<Float> = [for (core in 0...cores) capacityOf(core)];
      var best = 0.0;
      for (value in values)
         if (value > best) best = value;
      if (best <= 0)
      {
         values = [for (value in frequencies()) value];
         for (value in values)
            if (value > best) best = value;
      }
      return [for (value in values) best <= 0 || value <= 0 ? 1 : value / best];
   }

   static function capacityOf(core:Int):Float
   {
      return untyped __cpp__('(double)hxcpp_cpu_capacity({0})', core);
   }

   /**
      The cores in groups of the same strength, the strongest first.
   **/
   public static function clusters():Array<Array<Int>>
   {
      if (clusterList != null) return clusterList;
      var strength = strengths();
      var order = [for (core in 0...strength.length) core];
      order.sort(function(a, b) return strength[a] == strength[b] ? a - b : (strength[a] > strength[b] ? -1 : 1));
      var result:Array<Array<Int>> = [];
      var last = -1.0;
      for (core in order)
      {
         if (last < 0 || last - strength[core] > 0.04) result.push([]);
         result[result.length - 1].push(core);
         last = strength[core];
      }
      return clusterList = result;
   }

   static var clusterList:Array<Array<Int>> = null;

   /**
      How much of its speed the system lets the strongest core use now, from 0 to 1. It goes down when the device is hot.
   **/
   public static function speedLimit():Float
   {
      var core = clusters()[0][0];
      var most = maxFrequency(core);
      var limit:Int = untyped __cpp__('hxcpp_cpu_limit_freq({0})', core);
      return most <= 0 || limit <= 0 ? 1 : Math.min(1, limit / most);
   }

   /**
      Tells the system what the current thread is for.
      @param keepCores Leaves the choice of the cores to the system, for devices that are already told how long the frames take.
   **/
   public static function setRole(role:ThreadRole, keepCores:Bool = false):Bool
   {
      untyped __cpp__('hxcpp_cpu_save_power({0})', role == Background ? 1 : (role == Worker ? -1 : 0));
      var done = setQos(switch (role)
      {
         case Main: UserInteractive;
         case FrameHelper: UserInitiated;
         case Worker: Normal;
         default: Utility;
      });
      if (keepCores || untyped __cpp__('hxcpp_cpu_level_count(0) >= 0')) return done;
      var groups = clusters();
      if (groups.length < 2) return done;
      var chosen = new Array<Int>();
      switch (role)
      {
         case Main, FrameHelper:
            for (index in 0...groups.length - 1) chosen = chosen.concat(groups[index]);
            if (chosen.length < 2) chosen = [];
         case Background:
            for (index in 1...groups.length) chosen = chosen.concat(groups[index]);
         default:
      }
      if (chosen.length == 0) return unpin() || done;
      return pinCurrentThread(chosen) || done;
   }

   public static function pinToFastCores():Bool
   {
      if (!isHeterogeneous()) return false;
      if (untyped __cpp__('hxcpp_cpu_level_count(0) >= 0')) return setQos(UserInteractive);
      return pinCurrentThread(performanceCores());
   }

   public static function unpin():Bool
   {
      if (untyped __cpp__('hxcpp_cpu_level_count(0) >= 0')) return setQos(UserInitiated);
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

   public static function setQos(level:ThreadQos, relative:Int = 0):Bool
   {
      return untyped __cpp__('hxcpp_cpu_set_qos({0}, {1})', (level : Int), relative);
   }

   public static function setRealtime(periodMs:Float, workMs:Float, ?limitMs:Float):Bool
   {
      if (periodMs <= 0) return false;
      var limit = periodMs;
      if (limitMs != null) limit = limitMs;
      return untyped __cpp__('hxcpp_cpu_set_realtime({0}, {1}, {2})', periodMs, workMs, limit);
   }

   public static function clearRealtime():Bool
   {
      return untyped __cpp__('hxcpp_cpu_set_realtime(0, 0, 0)');
   }

   public static function report():String
   {
      var all = frequencies();
      var mhz = [for (value in all) value > 0 ? Std.string(Math.round(value / 1000)) : "?"];
      return 'cpu: $onlineCores/$cores cores, max MHz [${mhz.join(", ")}], ' + describeCores()
         + ', on core $currentCore, nice $nice, thread ${Math.round(threadTime * 10) / 10}s, process ${Math.round(processTime * 10) / 10}s';
   }

   static function describeCores():String
   {
      if (!isHeterogeneous()) return 'all cores alike';
      final fast = performanceCores();
      return fast.length < cores ? 'fast cores ${fast.join(",")}' : '$performanceCoreCount performance and $efficiencyCoreCount efficiency cores';
   }

   static function get_performanceCoreCount():Int
   {
      var count:Int = untyped __cpp__('hxcpp_cpu_level_count(0)');
      return count >= 0 ? count : performanceCores().length;
   }

   static function get_efficiencyCoreCount():Int
   {
      var count:Int = untyped __cpp__('hxcpp_cpu_level_count(1)');
      return count >= 0 ? count : cores - performanceCores().length;
   }

   static function get_qos():ThreadQos
   {
      return cast(untyped __cpp__('hxcpp_cpu_get_qos()') : Int);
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
