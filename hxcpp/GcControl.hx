package hxcpp;

#if cpp
import cpp.vm.Gc;
import hxcpp.Memory.MemoryPressure;

/**
 * Decides when the garbage collector runs, so its pauses land where nobody notices them.
 *
 * Call `update()` once per frame. During gameplay call `hold()` to stop automatic collections and
 * `release()` after; a collection that was going to happen soon runs at the end of a calm frame with `idle()`,
 * and loading screens call `loading()` for a full collection and compaction.
 */
class GcControl
{
   /**
    * Stops holding and collects anyway when the heap grew this many bytes during a hold.
    */
   public static var maxHoldGrowth:Float = 256 * 1024 * 1024;

   /**
    * `idle()` collects early when the next automatic collection is expected within this many seconds.
    */
   public static var idleLookahead:Float = 2.0;

   /**
    * A heap size in bytes that `update()` keeps under with a full collection and compaction. `0` turns it off.
    */
   public static var softLimit:Float = 0;

   /**
    * Called with the heap size when `softLimit` was crossed.
    */
   public static var onLimit:Null<Float->Void> = null;

   /**
    * Collects and compacts when `Memory` reports critical pressure.
    */
   public static var collectOnPressure(default, set):Bool = false;

   public static var holding(get, never):Bool;
   public static var heldCollections(default, null):Int = 0;
   public static var idleCollections(default, null):Int = 0;
   public static var limitCollections(default, null):Int = 0;

   static var holds:Int = 0;
   static var heapAtHold:Float = 0;
   static var pressureHooked:Bool = false;

   /**
    * Bytes in use by Haxe objects right now.
    */
   public static var heap(get, never):Float;

   /**
    * Bytes the collector holds from the system, used or free.
    */
   public static var reserved(get, never):Float;

   /**
    * Stops automatic collections until the matching `release()`. Calls nest.
    */
   public static function hold():Void
   {
      if (holds == 0)
      {
         heapAtHold = heap;
         Gc.enable(false);
      }
      holds++;
   }

   public static function release():Void
   {
      if (holds == 0) return;
      holds--;
      if (holds == 0) Gc.enable(true);
   }

   /**
    * Runs `body` with collections held.
    */
   public static function holdDuring<T>(body:Void->T):T
   {
      hold();
      try
      {
         var value = body();
         release();
         return value;
      }
      catch (e:Dynamic)
      {
         release();
         throw e;
      }
   }

   /**
    * Call it once per frame. Keeps the allocation rate measured, enforces `maxHoldGrowth` and `softLimit`.
    */
   public static function update():Void
   {
      GcStats.allocationRate();
      if (holds > 0 && heap - heapAtHold > maxHoldGrowth)
      {
         Gc.run(false);
         heldCollections++;
         heapAtHold = heap;
      }
      if (softLimit > 0)
      {
         var size = heap;
         if (size > softLimit)
         {
            Gc.run(true);
            Gc.compact();
            limitCollections++;
            if (onLimit != null) onLimit(size);
         }
      }
   }

   /**
    * Call it when a frame finished with time to spare. Collects now when an automatic collection
    * is expected within `idleLookahead` seconds, so it doesn't land in a busy frame. Returns whether it collected.
    */
   public static function idle():Bool
   {
      if (holds > 0) return false;
      var left = GcStats.secondsUntilCollect();
      if (left < 0 || left > idleLookahead) return false;
      Gc.run(false);
      idleCollections++;
      return true;
   }

   /**
    * A full collection and compaction, then freed native memory goes back to the system. For loading screens and
    * scene changes.
    */
   public static function loading():Void
   {
      Gc.run(true);
      Gc.compact();
      Memory.trim();
   }

   /**
    * Keeps this many free bytes after each collection, so collections happen less often for a bigger heap.
    */
   public static function headroom(bytes:Int):Void
   {
      Gc.setMinimumFreeSpace(bytes);
   }

   /**
    * Keeps this percentage of the heap free after each collection.
    */
   public static function targetFree(percent:Int):Void
   {
      Gc.setTargetFreeSpacePercentage(percent);
   }

   /**
    * Lets the heap grow to this many bytes before the first collection.
    */
   public static function workingMemory(bytes:Int):Void
   {
      Gc.setMinimumWorkingMemory(bytes);
   }

   public static function report():String
   {
      return 'heap ${Memory.format(heap)} of ${Memory.format(reserved)}, ${holding ? "held" : "free"}, idle collections $idleCollections, forced $heldCollections, limit $limitCollections';
   }

   static function onPressure(level:MemoryPressure):Void
   {
      if (collectOnPressure && level == Critical) loading();
   }

   static function set_collectOnPressure(value:Bool):Bool
   {
      collectOnPressure = value;
      if (value && !pressureHooked)
      {
         pressureHooked = true;
         Memory.onPressure(onPressure);
      }
      return value;
   }

   static inline function get_holding():Bool return holds > 0;

   static inline function get_heap():Float return Gc.memInfo64(Gc.MEM_INFO_USAGE);

   static inline function get_reserved():Float return Gc.memInfo64(Gc.MEM_INFO_RESERVED);
}
#end
