package hxcpp;

import haxe.Int64;
import haxe.io.Bytes;

/**
   Fast non-cryptographic hashes in native code: xxHash64, xxHash32, CRC32 and FNV-1a 64.
   Good for change detection, cache keys and file checksums. Do not use them for passwords or signatures.
   Every function takes an optional range, so part of a buffer can be hashed without copying it.
**/
#if cpp
@:cppFileCode('
#include <hx/FastHash.h>
')
#end
class Hash
{
   /**
      xxHash64 of `bytes` (or `length` bytes from `pos`). Very fast on large buffers.
   **/
   public static function xxh64(bytes:Bytes, pos:Int = 0, length:Int = -1, seed:Int = 0):Int64
   {
      final len:Int = range(bytes, pos, length);
      #if cpp
      var high:Int = 0;
      var low:Int = 0;
      final data = bytes.getData();
      untyped __cpp__('{ uint64_t h = hxh_xxh64({0} > 0 ? (const unsigned char *){1}->getBase() + {2} : (const unsigned char *)"", (size_t){0}, (uint64_t)(unsigned int){3}); {4} = (int)(h >> 32); {5} = (int)(h & 0xFFFFFFFFULL); }', len, data, pos, seed, high, low);
      return Int64.make(high, low);
      #else
      return Int64.make(0, xxh32(bytes, pos, length, seed));
      #end
   }

   /**
      xxHash32 of `bytes` (or `length` bytes from `pos`).
   **/
   public static function xxh32(bytes:Bytes, pos:Int = 0, length:Int = -1, seed:Int = 0):Int
   {
      final len:Int = range(bytes, pos, length);
      #if cpp
      final data = bytes.getData();
      return untyped __cpp__('(int)hxh_xxh32({0} > 0 ? (const unsigned char *){1}->getBase() + {2} : (const unsigned char *)"", (size_t){0}, (uint32_t){3})', len, data, pos, seed);
      #else
      var h:Int = 0x811C9DC5 ^ seed;
      for (i in pos...pos + len)
         h = (h ^ bytes.get(i)) * 0x01000193;
      return h;
      #end
   }

   /**
      CRC32 (the zip and PNG one) of `bytes`. Pass the previous result as `crc` to continue a checksum over several buffers.
   **/
   public static function crc32(bytes:Bytes, pos:Int = 0, length:Int = -1, crc:Int = 0):Int
   {
      final len:Int = range(bytes, pos, length);
      #if cpp
      final data = bytes.getData();
      return untyped __cpp__('(int)hxh_crc32({0} > 0 ? (const unsigned char *){1}->getBase() + {2} : (const unsigned char *)"", (size_t){0}, (uint32_t){3})', len, data, pos, crc);
      #else
      return haxe.crypto.Crc32.make(bytes.sub(pos, len));
      #end
   }

   /**
      FNV-1a 64 of `bytes`. Simple and quick on short keys.
   **/
   public static function fnv1a64(bytes:Bytes, pos:Int = 0, length:Int = -1):Int64
   {
      final len:Int = range(bytes, pos, length);
      #if cpp
      var high:Int = 0;
      var low:Int = 0;
      final data = bytes.getData();
      untyped __cpp__('{ uint64_t h = hxh_fnv1a64({0} > 0 ? (const unsigned char *){1}->getBase() + {2} : (const unsigned char *)"", (size_t){0}); {3} = (int)(h >> 32); {4} = (int)(h & 0xFFFFFFFFULL); }', len, data, pos, high, low);
      return Int64.make(high, low);
      #else
      return Int64.make(0, xxh32(bytes, pos, length));
      #end
   }

   /**
      xxHash64 of the UTF-8 form of `text`.
   **/
   public static inline function xxh64String(text:String, seed:Int = 0):Int64
   {
      return xxh64(Bytes.ofString(text), 0, -1, seed);
   }

   /**
      xxHash64 of `bytes` as 16 lowercase hex digits, handy as a cache key or file checksum.
   **/
   public static function xxh64Hex(bytes:Bytes, pos:Int = 0, length:Int = -1, seed:Int = 0):String
   {
      final value:Int64 = xxh64(bytes, pos, length, seed);
      return StringTools.hex(value.high, 8).toLowerCase() + StringTools.hex(value.low, 8).toLowerCase();
   }

   /**
      xxHash64 of a whole file, read in chunks so big files do not have to fit in memory twice.
      Returns null when the file cannot be read.
   **/
   #if sys
   public static function fileXxh64Hex(path:String):Null<String>
   {
      final file:Null<MappedFile> = MappedFile.open(path);
      if (file != null)
      {
         final hex:String = file.xxh64Hex();
         file.close();
         return hex;
      }
      try
      {
         return xxh64Hex(sys.io.File.getBytes(path));
      }
      catch (_:Dynamic)
      {
         return null;
      }
   }
   #end

   static inline function range(bytes:Bytes, pos:Int, length:Int):Int
   {
      if (pos < 0 || pos > bytes.length) throw haxe.io.Error.OutsideBounds;
      final len:Int = length < 0 ? bytes.length - pos : length;
      if (pos + len > bytes.length) throw haxe.io.Error.OutsideBounds;
      return len;
   }
}
