package hxcpp;

#if cpp
import sys.thread.Condition;

class RwLock
{
   public var readers(default, null):Int = 0;
   public var writing(default, null):Bool = false;

   var condition:Condition = new Condition();
   var waitingWriters:Int = 0;

   public function new() {}

   public function acquireRead():Void
   {
      condition.acquire();
      while (writing || waitingWriters > 0)
         condition.wait();
      readers++;
      condition.release();
   }

   public function tryAcquireRead():Bool
   {
      condition.acquire();
      var ok = !writing && waitingWriters == 0;
      if (ok) readers++;
      condition.release();
      return ok;
   }

   public function releaseRead():Void
   {
      condition.acquire();
      if (readers > 0) readers--;
      if (readers == 0) condition.broadcast();
      condition.release();
   }

   public function acquireWrite():Void
   {
      condition.acquire();
      waitingWriters++;
      while (writing || readers > 0)
         condition.wait();
      waitingWriters--;
      writing = true;
      condition.release();
   }

   public function tryAcquireWrite():Bool
   {
      condition.acquire();
      var ok = !writing && readers == 0;
      if (ok) writing = true;
      condition.release();
      return ok;
   }

   public function releaseWrite():Void
   {
      condition.acquire();
      writing = false;
      condition.broadcast();
      condition.release();
   }

   public inline function read<T>(work:Void->T):T
   {
      acquireRead();
      try
      {
         var result = work();
         releaseRead();
         return result;
      }
      catch (e:Dynamic)
      {
         releaseRead();
         throw e;
      }
   }

   public inline function write<T>(work:Void->T):T
   {
      acquireWrite();
      try
      {
         var result = work();
         releaseWrite();
         return result;
      }
      catch (e:Dynamic)
      {
         releaseWrite();
         throw e;
      }
   }
}
#end
