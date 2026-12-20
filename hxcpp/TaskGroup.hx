package hxcpp;

#if cpp
import sys.thread.Mutex;
import hxcpp.TaskPool.TaskFuture;

/**
 * A set of tasks followed together, such as everything a loading screen waits for:
 * progress, waiting for all of them, cancelling the ones that did not start and the first error.
 */
class TaskGroup
{
   public var total(default, null):Int = 0;
   public var done(get, never):Int;
   public var failed(get, never):Int;
   public var progress(get, never):Float;
   public var finished(get, never):Bool;
   public var firstError(default, null):Dynamic = null;

   var futures:Array<TaskFuture<Dynamic>> = [];
   var mutex:Mutex = new Mutex();
   var doneCount:Int = 0;
   var failedCount:Int = 0;
   var listeners:Array<TaskGroup->Void> = [];

   public function new() {}

   public function add<T>(future:TaskFuture<T>):TaskFuture<T>
   {
      mutex.acquire();
      futures.push(cast future);
      total++;
      mutex.release();
      (cast future : TaskFuture<Dynamic>).whenFinished(function()
      {
         mutex.acquire();
         doneCount++;
         if (future.state == Failed)
         {
            failedCount++;
            if (firstError == null) firstError = future.error;
         }
         var complete = doneCount == total;
         var list = complete ? listeners.copy() : [];
         mutex.release();
         for (listener in list) TaskPool.shared.dispatch(() -> listener(this));
      });
      return future;
   }

   public function run<T>(job:Void->T, priority:Int = 0, ?pool:TaskPool):TaskFuture<T>
   {
      return add((pool != null ? pool : TaskPool.shared).run(job, priority));
   }

   /**
    * Calls `listener` once every task so far is done, on the main thread when the pool sends callbacks there.
    */
   public function onDone(listener:TaskGroup->Void):Void
   {
      mutex.acquire();
      var now = total > 0 && doneCount == total;
      if (!now) listeners.push(listener);
      mutex.release();
      if (now) TaskPool.shared.dispatch(() -> listener(this));
   }

   public function wait(?timeout:Float):Bool
   {
      mutex.acquire();
      var list = futures.copy();
      mutex.release();
      return TaskPool.waitAll(list, timeout);
   }

   public function cancel():Int
   {
      mutex.acquire();
      var list = futures.copy();
      mutex.release();
      var count = 0;
      for (future in list)
         if (future.cancel()) count++;
      return count;
   }

   function get_done():Int
   {
      mutex.acquire();
      var value = doneCount;
      mutex.release();
      return value;
   }

   function get_failed():Int
   {
      mutex.acquire();
      var value = failedCount;
      mutex.release();
      return value;
   }

   function get_progress():Float
   {
      mutex.acquire();
      var value = total == 0 ? 1.0 : doneCount / total;
      mutex.release();
      return value;
   }

   function get_finished():Bool
   {
      mutex.acquire();
      var value = doneCount == total;
      mutex.release();
      return value;
   }
}
#end
