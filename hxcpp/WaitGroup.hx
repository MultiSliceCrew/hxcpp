package hxcpp;

#if cpp
import sys.thread.Condition;

class WaitGroup
{
   public var pending(get, never):Int;

   var condition:Condition = new Condition();
   var count:Int = 0;

   public function new(initial:Int = 0)
   {
      count = initial < 0 ? 0 : initial;
   }

   function get_pending():Int
   {
      condition.acquire();
      var value = count;
      condition.release();
      return value;
   }

   public function add(amount:Int = 1):Void
   {
      condition.acquire();
      count += amount;
      if (count <= 0)
      {
         count = 0;
         condition.broadcast();
      }
      condition.release();
   }

   public inline function done():Void
   {
      add(-1);
   }

   public function wait(?timeout:Float):Bool
   {
      var deadline = timeout == null ? 0.0 : haxe.Timer.stamp() + timeout;
      condition.acquire();
      while (count > 0)
      {
         if (timeout == null)
         {
            condition.wait();
            continue;
         }
         condition.release();
         var left = deadline - haxe.Timer.stamp();
         if (left <= 0) return false;
         Sys.sleep(left < 0.002 ? left : 0.002);
         condition.acquire();
      }
      condition.release();
      return true;
   }

   public function run(work:Void->Void):Void
   {
      add(1);
      sys.thread.Thread.create(() ->
      {
         try work() catch (e:Dynamic) {}
         done();
      });
   }
}
#end
