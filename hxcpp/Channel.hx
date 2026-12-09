package hxcpp;

#if cpp
import sys.thread.Mutex;
import sys.thread.Semaphore;

class Channel<T>
{
   public var capacity(default, null):Int;
   public var closed(default, null):Bool = false;
   public var length(get, never):Int;

   var items:Array<T> = [];
   var mutex:Mutex = new Mutex();
   var available:Semaphore;
   var slots:Semaphore;
   var waitingReceivers:Int = 0;
   var waitingSenders:Int = 0;

   public function new(capacity:Int = 0)
   {
      this.capacity = capacity;
      available = new Semaphore(0);
      slots = new Semaphore(capacity > 0 ? capacity : 0);
   }

   function get_length():Int
   {
      mutex.acquire();
      var count = items.length;
      mutex.release();
      return count;
   }

   public function send(value:T, ?timeout:Float):Bool
   {
      if (closed) return false;
      if (capacity > 0)
      {
         mutex.acquire();
         waitingSenders++;
         mutex.release();
         var ok = timeout == null ? {
            slots.acquire();
            true;
         } : slots.tryAcquire(timeout);
         mutex.acquire();
         waitingSenders--;
         mutex.release();
         if (!ok) return false;
         if (closed)
         {
            slots.release();
            return false;
         }
      }
      mutex.acquire();
      items.push(value);
      mutex.release();
      available.release();
      return true;
   }

   public function trySend(value:T):Bool
   {
      return send(value, 0);
   }

   public function receive(?timeout:Float):Null<T>
   {
      mutex.acquire();
      waitingReceivers++;
      mutex.release();
      var ok = timeout == null ? {
         available.acquire();
         true;
      } : available.tryAcquire(timeout);
      mutex.acquire();
      waitingReceivers--;
      if (!ok || items.length == 0)
      {
         mutex.release();
         return null;
      }
      var value = items.shift();
      mutex.release();
      if (capacity > 0) slots.release();
      return value;
   }

   public function tryReceive():Null<T>
   {
      return receive(0);
   }

   public function drain(?max:Int):Array<T>
   {
      var result:Array<T> = [];
      while (max == null || result.length < max)
      {
         if (!available.tryAcquire(0)) break;
         mutex.acquire();
         if (items.length == 0)
         {
            mutex.release();
            break;
         }
         result.push(items.shift());
         mutex.release();
         if (capacity > 0) slots.release();
      }
      return result;
   }

   public function close():Void
   {
      mutex.acquire();
      if (closed)
      {
         mutex.release();
         return;
      }
      closed = true;
      var receivers = waitingReceivers;
      var senders = waitingSenders;
      mutex.release();
      for (_ in 0...receivers) available.release();
      for (_ in 0...senders) slots.release();
   }

   public function iterator():Iterator<T>
   {
      var next:Null<T> = null;
      var fetched = false;
      return {
         hasNext: function()
         {
            if (!fetched)
            {
               next = receive(closed ? 0 : null);
               fetched = true;
            }
            return next != null;
         },
         next: function()
         {
            fetched = false;
            return next;
         }
      };
   }
}
#end
