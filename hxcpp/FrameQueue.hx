package hxcpp;

#if cpp
import sys.thread.Mutex;

/**
 * Work that has to run on the main thread, spread over frames: `update()` runs queued jobs until the
 * frame budget is spent, so uploading textures or building objects after a background load doesn't stall a frame.
 * Jobs may be added from any thread.
 */
class FrameQueue
{
   public static var main(default, null):FrameQueue = new FrameQueue();

   public var pending(get, never):Int;
   public var processed(default, null):Int = 0;
   public var onError:Null<Dynamic->Void> = null;

   var jobs:Array<{job:Void->Void, priority:Int, order:Int}> = [];
   var mutex:Mutex = new Mutex();
   var order:Int = 0;

   public function new() {}

   public function add(job:Void->Void, priority:Int = 0):Void
   {
      mutex.acquire();
      var entry = {job: job, priority: priority, order: order++};
      var index = jobs.length;
      while (index > 0 && jobs[index - 1].priority < priority)
         index--;
      jobs.insert(index, entry);
      mutex.release();
   }

   /**
    * Runs jobs until `budgetMs` milliseconds have passed, always at least one when any is queued.
    * Returns how many ran.
    */
   public function update(budgetMs:Float = 2):Int
   {
      var start = Clock.nowNs();
      var count = 0;
      while (true)
      {
         mutex.acquire();
         var next = jobs.length > 0 ? jobs.shift() : null;
         mutex.release();
         if (next == null) break;
         try next.job() catch (e:Dynamic)
         {
            if (onError != null) onError(e);
         }
         count++;
         processed++;
         if ((Clock.nowNs() - start) / 1000000 >= budgetMs) break;
      }
      return count;
   }

   /**
    * Runs everything that is queued, for a loading screen.
    */
   public function flush():Int
   {
      return update(Math.POSITIVE_INFINITY);
   }

   public function clear():Int
   {
      mutex.acquire();
      var count = jobs.length;
      jobs = [];
      mutex.release();
      return count;
   }

   function get_pending():Int
   {
      mutex.acquire();
      var count = jobs.length;
      mutex.release();
      return count;
   }
}
#end
