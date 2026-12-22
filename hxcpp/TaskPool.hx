package hxcpp;

#if cpp
import sys.thread.Deque;
import sys.thread.Lock;
import sys.thread.Mutex;
import sys.thread.Semaphore;
import sys.thread.Thread;

enum TaskState
{
   Pending;
   Running;
   Done;
   Failed;
   Cancelled;
}

class TaskFuture<T>
{
   public var state(default, null):TaskState = Pending;
   public var result(default, null):Null<T>;
   public var error(default, null):Dynamic;
   public var priority(default, null):Int;
   public var finished(get, never):Bool;

   @:allow(hxcpp.TaskPool) var job:Void->T;
   @:allow(hxcpp.TaskPool) var sequence:Int;
   var pool:TaskPool;
   var mutex:Mutex = new Mutex();
   var waiters:Lock = new Lock();
   var waiting:Int = 0;
   var callbacks:Array<TaskFuture<T>->Void> = [];
   var hooks:Array<Void->Void> = [];

   @:allow(hxcpp.TaskPool)
   function new(pool:TaskPool, job:Void->T, priority:Int, sequence:Int)
   {
      this.pool = pool;
      this.job = job;
      this.priority = priority;
      this.sequence = sequence;
   }

   function get_finished():Bool
   {
      return state == Done || state == Failed || state == Cancelled;
   }

   public function cancel():Bool
   {
      mutex.acquire();
      if (state != Pending)
      {
         mutex.release();
         return false;
      }
      state = Cancelled;
      job = null;
      mutex.release();
      if (pool != null) pool.forget(this);
      finish();
      return true;
   }

   /**
    * Runs `next` on the pool with this task's result once it is done, without going through the main thread.
    * When this task fails or is cancelled, the returned task fails or is cancelled too.
    */
   public function then<R>(next:T->R, priority:Int = 0):TaskFuture<R>
   {
      var chained:TaskFuture<R> = pool.deferred(() -> next(result), priority);
      whenFinished(function()
      {
         switch (state)
         {
            case Done: pool.schedule(chained);
            case Failed: chained.complete(null, error, true);
            default: chained.cancel();
         }
      });
      return chained;
   }

   @:allow(hxcpp.TaskPool)
   @:allow(hxcpp.TaskGroup)
   function whenFinished(hook:Void->Void):Void
   {
      mutex.acquire();
      if (finished)
      {
         mutex.release();
         hook();
         return;
      }
      hooks.push(hook);
      mutex.release();
   }

   public function onComplete(callback:TaskFuture<T>->Void):TaskFuture<T>
   {
      mutex.acquire();
      if (finished)
      {
         mutex.release();
         pool.dispatch(() -> callback(this));
         return this;
      }
      callbacks.push(callback);
      mutex.release();
      return this;
   }

   public function wait(?timeout:Float):Bool
   {
      mutex.acquire();
      if (finished)
      {
         mutex.release();
         return true;
      }
      waiting++;
      mutex.release();
      var ok = waiters.wait(timeout);
      if (!ok)
      {
         mutex.acquire();
         if (waiting > 0) waiting--;
         var done = finished;
         mutex.release();
         return done;
      }
      return true;
   }

   public function get(?timeout:Float):Null<T>
   {
      wait(timeout);
      if (state == Failed) throw error;
      return result;
   }

   @:allow(hxcpp.TaskPool)
   function begin():Bool
   {
      mutex.acquire();
      var ok = state == Pending;
      if (ok) state = Running;
      mutex.release();
      return ok;
   }

   @:allow(hxcpp.TaskPool)
   function complete(value:Null<T>, failure:Dynamic, failed:Bool)
   {
      mutex.acquire();
      result = value;
      error = failure;
      state = failed ? Failed : Done;
      job = null;
      mutex.release();
      finish();
   }

   function finish()
   {
      mutex.acquire();
      var list = callbacks;
      callbacks = [];
      var hookList = hooks;
      hooks = [];
      var count = waiting;
      waiting = 0;
      mutex.release();
      for (_ in 0...count) waiters.release();
      for (hook in hookList)
      {
         try hook() catch (e:Dynamic) pool.report(e);
      }
      for (callback in list) pool.dispatch(() -> callback(this));
   }
}

class TaskPool
{
   static var sharedPool:TaskPool;
   static var mainQueue:Deque<Void->Void> = new Deque();

   public static var shared(get, never):TaskPool;

   static function get_shared():TaskPool
   {
      if (sharedPool == null || sharedPool.closed) sharedPool = new TaskPool();
      return sharedPool;
   }

   public static function pollMain(maxCallbacks:Int = -1):Int
   {
      var count = 0;
      while (maxCallbacks < 0 || count < maxCallbacks)
      {
         var callback = mainQueue.pop(false);
         if (callback == null) break;
         callback();
         count++;
      }
      return count;
   }

   public var name(default, null):String;
   public var threadCount(default, null):Int;
   public var callbacksOnMain:Bool = true;
   public var onError:Null<Dynamic->Void> = null;
   public var closed(default, null):Bool = false;
   public var pending(get, never):Int;
   public var active(default, null):Int = 0;
   public var completed(default, null):Int = 0;

   var queue:Array<Dynamic> = [];
   var mutex:Mutex = new Mutex();
   var signal:Semaphore = new Semaphore(0);
   var exited:Semaphore = new Semaphore(0);
   var sequence:Int = 0;

   public var qos(default, null):Null<Cpu.ThreadQos>;

   public function new(?threads:Int, name:String = "TaskPool", ?qos:Cpu.ThreadQos)
   {
      this.name = name;
      #if (ios || mac || macos)
      this.qos = qos == null ? UserInitiated : qos;
      #else
      this.qos = qos;
      #end
      threadCount = threads != null && threads > 0 ? threads : defaultThreads();
      for (index in 0...threadCount)
         Thread.create(worker.bind(index));
   }

   public static function defaultThreads():Int
   {
      var cores = Cpu.cores;
      return cores > 2 ? cores - 1 : 1;
   }

   function get_pending():Int
   {
      mutex.acquire();
      var count = queue.length;
      mutex.release();
      return count;
   }

   public function run<T>(job:Void->T, priority:Int = 0):TaskFuture<T>
   {
      var future = deferred(job, priority);
      schedule(future);
      return future;
   }

   /**
    * Runs `job` once every task in `dependencies` is done. Fails when one of them fails,
    * and is cancelled when one of them is cancelled.
    */
   public function after<T>(dependencies:Array<TaskFuture<Dynamic>>, job:Void->T, priority:Int = 0):TaskFuture<T>
   {
      var future = deferred(job, priority);
      if (dependencies == null || dependencies.length == 0)
      {
         schedule(future);
         return future;
      }
      var lock = new Mutex();
      var left = dependencies.length;
      var settled = false;
      for (dependency in dependencies)
      {
         dependency.whenFinished(function()
         {
            lock.acquire();
            left--;
            var last = left == 0;
            var failed = dependency.state == Failed;
            var cancelled = dependency.state == Cancelled;
            var act = !settled && (last || failed || cancelled);
            if (act) settled = true;
            lock.release();
            if (!act) return;
            if (failed) future.complete(null, dependency.error, true);
            else if (cancelled) future.cancel();
            else schedule(future);
         });
      }
      return future;
   }

   /**
    * Splits `start...end` into chunks, maps each index on the pool and joins the results with `combine`.
    */
   public function reduce<R>(start:Int, end:Int, initial:R, map:Int->R, combine:(R, R) -> R, chunk:Int = 0):R
   {
      var count = end - start;
      if (count <= 0) return initial;
      if (chunk <= 0) chunk = Std.int(Math.max(1, Math.ceil(count / (threadCount * 4))));
      var futures:Array<TaskFuture<R>> = [];
      var from = start;
      while (from < end)
      {
         var a = from;
         var b = Std.int(Math.min(end, from + chunk));
         futures.push(run(function()
         {
            var value:R = map(a);
            for (i in a + 1...b) value = combine(value, map(i));
            return value;
         }));
         from = b;
      }
      var total = initial;
      for (future in futures) total = combine(total, future.get());
      return total;
   }

   @:allow(hxcpp.TaskFuture)
   function deferred<T>(job:Void->T, priority:Int):TaskFuture<T>
   {
      mutex.acquire();
      var future = new TaskFuture<T>(this, job, priority, sequence++);
      mutex.release();
      return future;
   }

   @:allow(hxcpp.TaskFuture)
   function schedule<T>(future:TaskFuture<T>):Void
   {
      if (closed)
      {
         future.complete(null, '$name is shut down', true);
         return;
      }
      mutex.acquire();
      var index = queue.length;
      while (index > 0 && (cast queue[index - 1] : TaskFuture<Dynamic>).priority < future.priority)
         index--;
      queue.insert(index, future);
      mutex.release();
      signal.release();
   }

   public function runVoid(job:Void->Void, priority:Int = 0):TaskFuture<Bool>
   {
      return run(() ->
      {
         job();
         return true;
      }, priority);
   }

   public function runAll<T>(jobs:Array<Void->T>, priority:Int = 0):Array<TaskFuture<T>>
   {
      return [for (job in jobs) run(job, priority)];
   }

   public static function waitAll<T>(futures:Array<TaskFuture<T>>, ?timeout:Float):Bool
   {
      var start = Sys.time();
      for (future in futures)
      {
         var left = timeout == null ? null : timeout - (Sys.time() - start);
         if (left != null && left <= 0) return false;
         if (!future.wait(left)) return false;
      }
      return true;
   }

   public function parallelFor(start:Int, end:Int, body:Int->Void, chunk:Int = 0):Void
   {
      var count = end - start;
      if (count <= 0) return;
      if (chunk <= 0) chunk = Std.int(Math.max(1, Math.ceil(count / (threadCount * 4))));
      var futures:Array<TaskFuture<Bool>> = [];
      var from = start;
      while (from < end)
      {
         var a = from;
         var b = Std.int(Math.min(end, from + chunk));
         futures.push(runVoid(() -> for (i in a...b) body(i)));
         from = b;
      }
      for (future in futures)
      {
         future.wait();
         if (future.state == Failed) throw future.error;
      }
   }

   public function map<A, B>(items:Array<A>, transform:A->B):Array<B>
   {
      var output:Array<B> = [];
      output.resize(items.length);
      parallelFor(0, items.length, i -> output[i] = transform(items[i]));
      return output;
   }

   public function cancelPending():Int
   {
      mutex.acquire();
      var list = queue;
      queue = [];
      mutex.release();
      var count = 0;
      for (item in list)
         if ((cast item : TaskFuture<Dynamic>).cancel()) count++;
      return count;
   }

   public function shutdown(waitForWorkers:Bool = true, cancelQueued:Bool = false):Void
   {
      if (closed) return;
      if (cancelQueued) cancelPending();
      closed = true;
      for (_ in 0...threadCount) signal.release();
      if (waitForWorkers)
         for (_ in 0...threadCount) exited.acquire();
   }

   @:allow(hxcpp.TaskFuture)
   function forget(future:TaskFuture<Dynamic>)
   {
      mutex.acquire();
      queue.remove(future);
      mutex.release();
   }

   @:allow(hxcpp.TaskFuture)
   @:allow(hxcpp.TaskGroup)
   function dispatch(callback:Void->Void)
   {
      if (callbacksOnMain) mainQueue.add(callback);
      else
      {
         try callback() catch (e:Dynamic) report(e);
      }
   }

   @:allow(hxcpp.TaskFuture)
   function report(e:Dynamic)
   {
      if (onError != null) onError(e);
   }

   function worker(index:Int)
   {
      try Cpu.setThreadName('$name ${index + 1}') catch (_:Dynamic) {}
      if (qos != null) Cpu.setQos(qos);
      while (true)
      {
         signal.acquire();
         mutex.acquire();
         var next:TaskFuture<Dynamic> = queue.length > 0 ? cast queue.shift() : null;
         if (next != null) active++;
         mutex.release();
         if (next == null)
         {
            if (closed) break;
            continue;
         }
         if (next.begin())
         {
            var job = next.job;
            try
            {
               var value = job();
               next.complete(value, null, false);
            }
            catch (e:Dynamic)
            {
               report(e);
               next.complete(null, e, true);
            }
         }
         mutex.acquire();
         active--;
         completed++;
         mutex.release();
      }
      exited.release();
   }
}
#end
