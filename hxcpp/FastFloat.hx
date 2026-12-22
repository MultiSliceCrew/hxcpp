package hxcpp;

import haxe.io.Bytes;

/**
   Native loops over many numbers at once, for the data games rebuild every frame: vertices, colors and audio samples.
   They use NEON on ARM64 and SSE2 on x86.

   Positions and counts are in numbers, not bytes. `Bytes` hold 32-bit floats, like a `Float32Array`; `bytePos` says
   where in the bytes the first number is. Ranges are checked once per call, and a call that does not fit throws.
**/
#if cpp
@:cppFileCode('
#include <hx/FastFloat.h>
')
#end
class FastFloat
{
   /**
      Copies `count` numbers of `source` from `sourcePos` into `target` as 32-bit floats.
   **/
   public static function copyToBytes(target:Bytes, bytePos:Int, source:Array<Float>, sourcePos:Int, count:Int):Void
   {
      if (count <= 0) return;
      checkBytes(target, bytePos, count);
      if (sourcePos < 0 || sourcePos + count > source.length) throw "FastFloat: the source range is out of bounds";
      #if cpp
      final data = target.getData();
      untyped __cpp__('hxf_to_f32((float *)({0}->getBase() + {1}), (const double *){2}->getBase() + {3}, (size_t){4})', data, bytePos, source, sourcePos, count);
      #else
      for (i in 0...count) target.setFloat(bytePos + i * 4, source[sourcePos + i]);
      #end
   }

   /**
      Sets `count` numbers to `value`.
   **/
   public static function fill(target:Bytes, bytePos:Int, count:Int, value:Float):Void
   {
      if (count <= 0) return;
      checkBytes(target, bytePos, count);
      #if cpp
      final data = target.getData();
      untyped __cpp__('hxf_fill((float *)({0}->getBase() + {1}), (float){2}, (size_t){3})', data, bytePos, value, count);
      #else
      for (i in 0...count) target.setFloat(bytePos + i * 4, value);
      #end
   }

   /**
      Multiplies `count` numbers by `factor`.
   **/
   public static function scale(target:Bytes, bytePos:Int, count:Int, factor:Float):Void
   {
      if (count <= 0) return;
      checkBytes(target, bytePos, count);
      #if cpp
      final data = target.getData();
      untyped __cpp__('hxf_scale((float *)({0}->getBase() + {1}), (float){2}, (size_t){3})', data, bytePos, factor, count);
      #else
      for (i in 0...count) target.setFloat(bytePos + i * 4, target.getFloat(bytePos + i * 4) * factor);
      #end
   }

   /**
      Adds `source * factor` to `target`, number by number. Mixes audio, for example. The ranges must not overlap.
   **/
   public static function add(target:Bytes, bytePos:Int, source:Bytes, sourceBytePos:Int, count:Int, factor:Float = 1):Void
   {
      if (count <= 0) return;
      checkBytes(target, bytePos, count);
      checkBytes(source, sourceBytePos, count);
      #if cpp
      final to = target.getData();
      final from = source.getData();
      untyped __cpp__('hxf_add((float *)({0}->getBase() + {1}), (const float *)({2}->getBase() + {3}), (float){4}, (size_t){5})', to, bytePos, from, sourceBytePos, factor, count);
      #else
      for (i in 0...count) target.setFloat(bytePos + i * 4, target.getFloat(bytePos + i * 4) + source.getFloat(sourceBytePos + i * 4) * factor);
      #end
   }

   /**
      Keeps `count` numbers between `low` and `high`.
   **/
   public static function clamp(target:Bytes, bytePos:Int, count:Int, low:Float, high:Float):Void
   {
      if (count <= 0) return;
      checkBytes(target, bytePos, count);
      #if cpp
      final data = target.getData();
      untyped __cpp__('hxf_clamp((float *)({0}->getBase() + {1}), (float){2}, (float){3}, (size_t){4})', data, bytePos, low, high, count);
      #else
      for (i in 0...count)
         target.setFloat(bytePos + i * 4, Math.max(low, Math.min(high, target.getFloat(bytePos + i * 4))));
      #end
   }

   /**
      The biggest distance from zero in `count` numbers, like the peak level of audio samples.
   **/
   public static function peak(source:Bytes, bytePos:Int, count:Int):Float
   {
      if (count <= 0) return 0;
      checkBytes(source, bytePos, count);
      #if cpp
      final data = source.getData();
      return untyped __cpp__('(double)hxf_peak((const float *)({0}->getBase() + {1}), (size_t){2})', data, bytePos, count);
      #else
      var best:Float = 0;
      for (i in 0...count) best = Math.max(best, Math.abs(source.getFloat(bytePos + i * 4)));
      return best;
      #end
   }

   /**
      The root mean square of `count` numbers, like the loudness of audio samples.
   **/
   public static function rms(source:Bytes, bytePos:Int, count:Int):Float
   {
      if (count <= 0) return 0;
      checkBytes(source, bytePos, count);
      #if cpp
      final data = source.getData();
      final total:Float = untyped __cpp__('hxf_sum_squares((const float *)({0}->getBase() + {1}), (size_t){2})', data, bytePos, count);
      #else
      var total:Float = 0;
      for (i in 0...count)
      {
         final value:Float = source.getFloat(bytePos + i * 4);
         total += value * value;
      }
      #end
      return Math.sqrt(total / count);
   }

   /**
      Moves `count` points by a 2D matrix. `stride` is how many numbers there are from one point to the next.
   **/
   public static function transformPoints(target:Bytes, bytePos:Int, count:Int, stride:Int, a:Float, b:Float, c:Float, d:Float, tx:Float, ty:Float):Void
   {
      if (count <= 0) return;
      if (stride < 2) throw "FastFloat: the stride must be 2 or more";
      checkBytes(target, bytePos, (count - 1) * stride + 2);
      #if cpp
      final data = target.getData();
      untyped __cpp__('hxf_transform_points((float *)({0}->getBase() + {1}), (size_t){2}, (size_t){3}, {4}, {5}, {6}, {7}, {8}, {9})', data, bytePos, count, stride, a, b, c, d, tx, ty);
      #else
      for (i in 0...count)
      {
         final at:Int = bytePos + i * stride * 4;
         final x:Float = target.getFloat(at);
         final y:Float = target.getFloat(at + 4);
         target.setFloat(at, x * a + y * c + tx);
         target.setFloat(at + 4, x * b + y * d + ty);
      }
      #end
   }

   /**
      Builds the vertices of `count` textured quads: x, y, u and v for the top left, top right, bottom left and bottom
      right corners, 16 numbers per quad.

      `rects` has x, y, width and height for each rectangle of the texture. `indices` picks the rectangle of each quad,
      or `null` to use them in order. `transforms` has `stride` numbers per quad: 0 (none), 2 (tx, ty), 4 (a, b, c, d)
      or 6 (all). Quads with a bad index or without an area come out as zeros and draw nothing.
   **/
   public static function buildQuads(target:Bytes, bytePos:Int, rects:Array<Float>, indices:Null<Array<Int>>, transforms:Null<Array<Float>>, stride:Int,
      count:Int, textureWidth:Float, textureHeight:Float):Void
   {
      if (count <= 0) return;
      checkBytes(target, bytePos, count * 16);
      if (stride != 0 && stride != 2 && stride != 4 && stride != 6) throw "FastFloat: the transform stride must be 0, 2, 4 or 6";
      if (stride != 0 && (transforms == null || transforms.length < count * stride)) throw "FastFloat: there are not enough transforms";
      if (indices != null && indices.length < count) throw "FastFloat: there are not enough indices";
      final rectCount:Int = Std.int(rects.length / 4);
      #if cpp
      final data = target.getData();
      final indexData:Array<Int> = indices;
      final transformData:Array<Float> = transforms;
      untyped __cpp__('hxf_quads((float *)({0}->getBase() + {1}), (const double *){2}->getBase(), {3}, {4} == null() ? (const int *)0 : (const int *){4}->getBase(), {5} == null() ? (const double *)0 : (const double *){5}->getBase(), {6}, {7}, {8}, {9})',
         data, bytePos, rects, rectCount, indexData, transformData, stride, count, textureWidth, textureHeight);
      #else
      for (i in 0...count)
      {
         final at:Int = bytePos + i * 64;
         final index:Int = indices != null ? indices[i] : i;
         final w:Float = index >= 0 && index < rectCount ? rects[index * 4 + 2] : 0;
         final h:Float = index >= 0 && index < rectCount ? rects[index * 4 + 3] : 0;
         if (!(w > 0 && h > 0))
         {
            target.fill(at, 64, 0);
            continue;
         }
         final x:Float = rects[index * 4];
         final y:Float = rects[index * 4 + 1];
         final t:Int = i * stride;
         final full:Bool = stride >= 4;
         final a:Float = full ? transforms[t] : 1;
         final b:Float = full ? transforms[t + 1] : 0;
         final c:Float = full ? transforms[t + 2] : 0;
         final d:Float = full ? transforms[t + 3] : 1;
         final tx:Float = stride == 6 ? transforms[t + 4] : (stride == 2 ? transforms[t] : x);
         final ty:Float = stride == 6 ? transforms[t + 5] : (stride == 2 ? transforms[t + 1] : y);
         for (corner in 0...4)
         {
            final cw:Float = corner & 1 != 0 ? w : 0;
            final ch:Float = corner & 2 != 0 ? h : 0;
            target.setFloat(at + corner * 16, cw * a + ch * c + tx);
            target.setFloat(at + corner * 16 + 4, cw * b + ch * d + ty);
            target.setFloat(at + corner * 16 + 8, (x + cw) / textureWidth);
            target.setFloat(at + corner * 16 + 12, (y + ch) / textureHeight);
         }
      }
      #end
   }

   static inline function checkBytes(bytes:Bytes, bytePos:Int, count:Int):Void
   {
      if (bytePos < 0 || bytePos + count * 4 > bytes.length) throw "FastFloat: the range does not fit in the bytes";
   }
}
