package hxcpp;

#if cpp
import sys.thread.Mutex;

class Once<T>
{
   public var done(default, null):Bool = false;

   var mutex:Mutex = new Mutex();
   var factory:Void->T;
   var value:Null<T> = null;
   var error:Dynamic = null;
   var failed:Bool = false;

   public function new(factory:Void->T)
   {
      this.factory = factory;
   }

   public function get():T
   {
      if (done)
      {
         if (failed) throw error;
         return value;
      }
      mutex.acquire();
      if (!done)
      {
         try
         {
            value = factory();
         }
         catch (e:Dynamic)
         {
            error = e;
            failed = true;
         }
         factory = null;
         done = true;
      }
      mutex.release();
      if (failed) throw error;
      return value;
   }

   public function peek():Null<T>
   {
      return done && !failed ? value : null;
   }
}
#end
