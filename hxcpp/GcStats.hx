package hxcpp;

#if cpp
import cpp.vm.Gc;

class GcStats
{
   public static inline var COLLECTIONS:Int = 10;
   public static inline var MAJOR_COLLECTIONS:Int = 11;
   public static inline var LAST_PAUSE_MS:Int = 12;
   public static inline var TOTAL_PAUSE_MS:Int = 13;
   public static inline var MAX_PAUSE_MS:Int = 14;
   public static inline var SECONDS_SINCE_COLLECT:Int = 15;
   public static inline var COMPACTIONS:Int = 16;
   public static inline var RESET_PAUSE_STATS:Int = 17;

   public static var collections(get, never):Int;
   public static var majorCollections(get, never):Int;
   public static var compactions(get, never):Int;
   public static var lastPauseMs(get, never):Float;
   public static var totalPauseMs(get, never):Float;
   public static var maxPauseMs(get, never):Float;
   public static var secondsSinceCollect(get, never):Float;

   static var frameStartCollections:Int = 0;
   static var frameStartPause:Float = 0;

   public static function averagePauseMs():Float
   {
      var count = collections;
      return count <= 0 ? 0 : totalPauseMs / count;
   }

   public static function resetPauses():Void
   {
      Gc.memInfo64(RESET_PAUSE_STATS);
   }

   public static function beginFrame():Void
   {
      frameStartCollections = collections;
      frameStartPause = totalPauseMs;
   }

   public static function frameCollections():Int
   {
      return collections - frameStartCollections;
   }

   public static function framePauseMs():Float
   {
      return Math.max(0, totalPauseMs - frameStartPause);
   }

   public static function report():String
   {
      return 'gc: ${collections} collections (${majorCollections} major, ${compactions} compactions), '
         + 'last pause ${round(lastPauseMs)}ms, max ${round(maxPauseMs)}ms, average ${round(averagePauseMs())}ms, total ${round(totalPauseMs)}ms, '
         + 'memory ${round(Gc.memInfo64(Gc.MEM_INFO_USAGE) / 1048576)}MB used, ${round(Gc.memInfo64(Gc.MEM_INFO_RESERVED) / 1048576)}MB reserved';
   }

   static inline function round(value:Float):Float
   {
      return Math.round(value * 100) / 100;
   }

   static inline function get_collections():Int return Std.int(Gc.memInfo64(COLLECTIONS));
   static inline function get_majorCollections():Int return Std.int(Gc.memInfo64(MAJOR_COLLECTIONS));
   static inline function get_compactions():Int return Std.int(Gc.memInfo64(COMPACTIONS));
   static inline function get_lastPauseMs():Float return Gc.memInfo64(LAST_PAUSE_MS);
   static inline function get_totalPauseMs():Float return Gc.memInfo64(TOTAL_PAUSE_MS);
   static inline function get_maxPauseMs():Float return Gc.memInfo64(MAX_PAUSE_MS);
   static inline function get_secondsSinceCollect():Float return Gc.memInfo64(SECONDS_SINCE_COLLECT);
}
#end
