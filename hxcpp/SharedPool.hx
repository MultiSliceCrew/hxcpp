package hxcpp;

#if cpp
import sys.thread.Mutex;

class SharedPool<T>
{
   public var maxSize:Int;
   public var created(default, null):Int = 0;
   public var reused(default, null):Int = 0;
   public var available(get, never):Int;

   var mutex:Mutex = new Mutex();
   var items:Array<T> = [];
   var factory:Void->T;
   var reset:Null<T->Void>;

   public function new(factory:Void->T, ?reset:T->Void, maxSize:Int = 64)
   {
      this.factory = factory;
      this.reset = reset;
      this.maxSize = maxSize;
   }

   function get_available():Int
   {
      mutex.acquire();
      var value = items.length;
      mutex.release();
      return value;
   }

   public function get():T
   {
      mutex.acquire();
      var item = items.pop();
      if (item != null) reused++;
      else created++;
      mutex.release();
      return item != null ? item : factory();
   }

   public function put(item:T):Bool
   {
      if (item == null) return false;
      if (reset != null) reset(item);
      mutex.acquire();
      var kept = items.length < maxSize && items.indexOf(item) < 0;
      if (kept) items.push(item);
      mutex.release();
      return kept;
   }

   public function use<R>(work:T->R):R
   {
      var item = get();
      try
      {
         var result = work(item);
         put(item);
         return result;
      }
      catch (e:Dynamic)
      {
         put(item);
         throw e;
      }
   }

   public function warm(count:Int):Void
   {
      var made = [for (_ in 0...count) factory()];
      mutex.acquire();
      for (item in made)
         if (items.length < maxSize) items.push(item);
      created += made.length;
      mutex.release();
   }

   public function clear():Void
   {
      mutex.acquire();
      items = [];
      mutex.release();
   }
}
#end
