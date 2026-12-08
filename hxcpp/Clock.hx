package hxcpp;

#if cpp
@:cppFileCode('
#include <chrono>
#include <thread>
#include <ctime>
#if defined(_WIN32)
#include <windows.h>
#endif

static double hxcpp_clock_now_ns()
{
   using namespace std::chrono;
   return (double)duration_cast<nanoseconds>(steady_clock::now().time_since_epoch()).count();
}

static void hxcpp_clock_sleep_ns(double ns)
{
   if (ns <= 0) return;
   std::this_thread::sleep_for(std::chrono::nanoseconds((long long)ns));
}

static void hxcpp_clock_yield()
{
   std::this_thread::yield();
}

static double hxcpp_clock_wall_ms()
{
   using namespace std::chrono;
   return (double)duration_cast<milliseconds>(system_clock::now().time_since_epoch()).count();
}

static int hxcpp_clock_set_timer_resolution(int ms)
{
#if defined(_WIN32)
   typedef unsigned int (__stdcall *TimePeriodFn)(unsigned int);
   static HMODULE winmm = 0;
   static TimePeriodFn beginPeriod = 0;
   static TimePeriodFn endPeriod = 0;
   static int current = 0;
   if (!winmm)
   {
      winmm = LoadLibraryA("winmm.dll");
      if (!winmm) return 0;
      beginPeriod = (TimePeriodFn)GetProcAddress(winmm, "timeBeginPeriod");
      endPeriod = (TimePeriodFn)GetProcAddress(winmm, "timeEndPeriod");
   }
   if (!beginPeriod || !endPeriod) return 0;
   if (current > 0) { endPeriod((unsigned int)current); current = 0; }
   if (ms > 0 && beginPeriod((unsigned int)ms) == 0) current = ms;
   return current;
#else
   return ms > 0 ? 1 : 0;
#endif
}
')
#end
class Clock
{
   public static var spinThreshold:Float = 0.002;

   static var origin:Float = -1;
   static var sleepOvershoot:Float = 0;

   public static function nowNs():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_clock_now_ns()');
      #else
      return haxe.Timer.stamp() * 1e9;
      #end
   }

   public static inline function nowMs():Float
   {
      return nowNs() / 1e6;
   }

   public static inline function now():Float
   {
      return nowNs() / 1e9;
   }

   public static function sinceStart():Float
   {
      final current:Float = now();
      if (origin < 0) origin = current;
      return current - origin;
   }

   public static function wallMs():Float
   {
      #if cpp
      return untyped __cpp__('hxcpp_clock_wall_ms()');
      #else
      return Date.now().getTime();
      #end
   }

   public static function sleep(seconds:Float):Void
   {
      if (seconds <= 0) return;
      #if cpp
      untyped __cpp__('hxcpp_clock_sleep_ns({0})', seconds * 1e9);
      #else
      Sys.sleep(seconds);
      #end
   }

   public static function yieldThread():Void
   {
      #if cpp
      untyped __cpp__('hxcpp_clock_yield()');
      #end
   }

   public static function sleepPrecise(seconds:Float):Float
   {
      final start:Float = now();
      final target:Float = start + seconds;
      waitUntil(target);
      return now() - start;
   }

   public static function waitUntil(target:Float):Void
   {
      while (true)
      {
         final remaining:Float = target - now();
         if (remaining <= 0) return;
         final margin:Float = spinThreshold + sleepOvershoot;
         if (remaining > margin)
         {
            final before:Float = now();
            final requested:Float = remaining - margin;
            sleep(requested);
            final overshoot:Float = (now() - before) - requested;
            sleepOvershoot = sleepOvershoot * 0.9 + Math.max(0, Math.min(overshoot, 0.01)) * 0.1;
         }
         else
         {
            yieldThread();
         }
      }
   }

   public static function setTimerResolution(milliseconds:Int):Bool
   {
      #if cpp
      final result:Int = untyped __cpp__('hxcpp_clock_set_timer_resolution({0})', milliseconds);
      return result > 0;
      #else
      return false;
      #end
   }

   public static inline function measure(work:Void->Void):Float
   {
      final start:Float = nowNs();
      work();
      return (nowNs() - start) / 1e6;
   }
}

class FramePacer
{
   public var targetFps(default, set):Float;
   public var frameTime(default, null):Float;
   public var lastFrameTime(default, null):Float = 0;
   public var maxCatchUp:Float = 0.25;

   var nextFrame:Float = -1;

   public function new(targetFps:Float = 60)
   {
      this.targetFps = targetFps;
   }

   public function wait():Float
   {
      final current:Float = Clock.now();
      if (nextFrame < 0) nextFrame = current;
      nextFrame += frameTime;
      if (current - nextFrame > maxCatchUp) nextFrame = current;
      Clock.waitUntil(nextFrame);
      final finished:Float = Clock.now();
      final previous:Float = lastStamp < 0 ? finished - frameTime : lastStamp;
      lastFrameTime = finished - previous;
      lastStamp = finished;
      return lastFrameTime;
   }

   public function reset():Void
   {
      nextFrame = -1;
      lastStamp = -1;
   }

   var lastStamp:Float = -1;

   function set_targetFps(value:Float):Float
   {
      targetFps = value <= 0 ? 60 : value;
      frameTime = 1 / targetFps;
      return targetFps;
   }
}

class Stopwatch
{
   public var running(default, null):Bool = false;
   public var elapsed(get, never):Float;
   public var elapsedMs(get, never):Float;
   public var laps(default, null):Array<Float> = [];

   var startedAt:Float = 0;
   var accumulated:Float = 0;
   var lastLap:Float = 0;

   public function new(start:Bool = false)
   {
      if (start) this.start();
   }

   public function start():Stopwatch
   {
      if (!running)
      {
         running = true;
         startedAt = Clock.now();
      }
      return this;
   }

   public function stop():Float
   {
      if (running)
      {
         accumulated += Clock.now() - startedAt;
         running = false;
      }
      return accumulated;
   }

   public function restart():Stopwatch
   {
      reset();
      return start();
   }

   public function reset():Void
   {
      running = false;
      accumulated = 0;
      lastLap = 0;
      laps = [];
   }

   public function lap():Float
   {
      final total:Float = elapsed;
      final value:Float = total - lastLap;
      lastLap = total;
      laps.push(value);
      return value;
   }

   function get_elapsed():Float
   {
      return running ? accumulated + (Clock.now() - startedAt) : accumulated;
   }

   inline function get_elapsedMs():Float
   {
      return elapsed * 1000;
   }
}
