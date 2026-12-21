package hxcpp;

import haxe.Int64;
import haxe.io.Bytes;

/**
   A read-only file mapped into memory. The system loads only the pages that are read and can drop them again
   under memory pressure, so reading a few parts of a big file (an asset pack, a long song) costs much less memory
   than loading it whole. Use `readBytes` or `readInto` to copy parts out, and `close` when done.
**/
#if cpp
@:cppFileCode('
#include <string.h>
#include <hx/FastHash.h>
#if defined(_WIN32)
#include <windows.h>
#else
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#endif

struct HxMappedFile
{
   unsigned char *data;
   size_t length;
#if defined(_WIN32)
   HANDLE file;
   HANDLE mapping;
#endif
};

static HxMappedFile *hx_mapped_open(const char *path)
{
   HxMappedFile *mapped = new HxMappedFile();
   mapped->data = 0;
   mapped->length = 0;
#if defined(_WIN32)
   int wide = MultiByteToWideChar(CP_UTF8, 0, path, -1, 0, 0);
   wchar_t *name = new wchar_t[wide > 0 ? wide : 1];
   MultiByteToWideChar(CP_UTF8, 0, path, -1, name, wide);
   mapped->file = CreateFileW(name, GENERIC_READ, FILE_SHARE_READ, 0, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0);
   delete[] name;
   mapped->mapping = 0;
   if (mapped->file == INVALID_HANDLE_VALUE) { delete mapped; return 0; }
   LARGE_INTEGER size;
   if (!GetFileSizeEx(mapped->file, &size)) { CloseHandle(mapped->file); delete mapped; return 0; }
   mapped->length = (size_t)size.QuadPart;
   if (mapped->length > 0)
   {
      mapped->mapping = CreateFileMappingW(mapped->file, 0, PAGE_READONLY, 0, 0, 0);
      if (!mapped->mapping) { CloseHandle(mapped->file); delete mapped; return 0; }
      mapped->data = (unsigned char *)MapViewOfFile(mapped->mapping, FILE_MAP_READ, 0, 0, 0);
      if (!mapped->data) { CloseHandle(mapped->mapping); CloseHandle(mapped->file); delete mapped; return 0; }
   }
#else
   int fd = open(path, O_RDONLY);
   if (fd < 0) { delete mapped; return 0; }
   struct stat info;
   if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode)) { close(fd); delete mapped; return 0; }
   mapped->length = (size_t)info.st_size;
   if (mapped->length > 0)
   {
      void *data = mmap(0, mapped->length, PROT_READ, MAP_PRIVATE, fd, 0);
      if (data == MAP_FAILED) { close(fd); delete mapped; return 0; }
      mapped->data = (unsigned char *)data;
   }
   close(fd);
#endif
   return mapped;
}

static void hx_mapped_close(HxMappedFile *mapped)
{
   if (!mapped) return;
#if defined(_WIN32)
   if (mapped->data) UnmapViewOfFile(mapped->data);
   if (mapped->mapping) CloseHandle(mapped->mapping);
   if (mapped->file != INVALID_HANDLE_VALUE) CloseHandle(mapped->file);
#else
   if (mapped->data) munmap(mapped->data, mapped->length);
#endif
   delete mapped;
}

static void hx_mapped_advise(HxMappedFile *mapped, size_t pos, size_t length, int mode)
{
#if !defined(_WIN32)
   if (!mapped || !mapped->data || length == 0) return;
   long page = sysconf(_SC_PAGESIZE);
   size_t start = pos - (pos % (size_t)page);
   int advice = mode == 0 ? MADV_SEQUENTIAL : mode == 1 ? MADV_RANDOM : mode == 2 ? MADV_WILLNEED : MADV_DONTNEED;
   madvise(mapped->data + start, length + (pos - start), advice);
#endif
}
')
#end
class MappedFile
{
   /**
      The file size in bytes.
   **/
   public var length(default, null):Int = 0;

   /**
      The path the file was opened from.
   **/
   public var path(default, null):String;

   /**
      True until `close` is called.
   **/
   public var isOpen(get, never):Bool;

   #if cpp
   var handle:cpp.RawPointer<cpp.Void> = null;
   #end

   function new(path:String)
   {
      this.path = path;
   }

   /**
      Maps the file at `path`. Returns null when it cannot be opened or mapped, or on targets without mapping;
      then read it the normal way. Files over 2 GB are not supported.
   **/
   public static function open(path:String):Null<MappedFile>
   {
      #if cpp
      final file:MappedFile = new MappedFile(path);
      final native:cpp.RawPointer<cpp.Void> = untyped __cpp__('(void *)hx_mapped_open({0}.utf8_str())', path);
      if (native == null) return null;
      final size:Float = untyped __cpp__('(double)((HxMappedFile *){0})->length', native);
      if (size > 2147483647)
      {
         untyped __cpp__('hx_mapped_close((HxMappedFile *){0})', native);
         return null;
      }
      file.handle = native;
      file.length = Std.int(size);
      cpp.vm.Gc.setFinalizer(file, cpp.Function.fromStaticFunction(finalize));
      return file;
      #else
      return null;
      #end
   }

   /**
      Reads one byte.
   **/
   public function get(pos:Int):Int
   {
      check(pos, 1);
      #if cpp
      return untyped __cpp__('(int)((HxMappedFile *){0})->data[{1}]', handle, pos);
      #else
      return 0;
      #end
   }

   /**
      Copies `len` bytes from `pos` into a new Bytes.
   **/
   public function readBytes(pos:Int, len:Int):Bytes
   {
      final result:Bytes = Bytes.alloc(len);
      readInto(result, 0, pos, len);
      return result;
   }

   /**
      Copies `len` bytes from `pos` in the file into `target` at `targetPos`.
   **/
   public function readInto(target:Bytes, targetPos:Int, pos:Int, len:Int):Void
   {
      check(pos, len);
      if (targetPos < 0 || targetPos + len > target.length) throw haxe.io.Error.OutsideBounds;
      if (len == 0) return;
      #if cpp
      final data = target.getData();
      untyped __cpp__('memcpy({0}->getBase() + {1}, ((HxMappedFile *){2})->data + {3}, (size_t){4})', data, targetPos, handle, pos, len);
      #end
   }

   /**
      Reads `len` bytes from `pos` as UTF-8 text.
   **/
   public function readString(pos:Int, len:Int):String
   {
      return readBytes(pos, len).toString();
   }

   /**
      Copies the whole file into Bytes.
   **/
   public inline function readAll():Bytes
   {
      return readBytes(0, length);
   }

   /**
      xxHash64 of a part of the file (all of it by default) as hex, without copying it.
   **/
   public function xxh64Hex(pos:Int = 0, len:Int = -1, seed:Int = 0):String
   {
      final size:Int = len < 0 ? length - pos : len;
      check(pos, size);
      #if cpp
      var high:Int = 0;
      var low:Int = 0;
      untyped __cpp__('{ HxMappedFile *m = (HxMappedFile *){0}; uint64_t h = hxh_xxh64({1} > 0 ? m->data + {2} : (const unsigned char *)"", (size_t){1}, (uint64_t)(unsigned int){3}); {4} = (int)(h >> 32); {5} = (int)(h & 0xFFFFFFFFULL); }', handle, size, pos, seed, high, low);
      return StringTools.hex(high, 8).toLowerCase() + StringTools.hex(low, 8).toLowerCase();
      #else
      return '';
      #end
   }

   /**
      Tells the system how a range will be read, so it can read ahead or let go of pages:
      `Sequential`, `Random`, `WillNeed` (start loading now) or `DontNeed` (pages can be dropped).
      Does nothing on Windows.
   **/
   public function advise(hint:MappedFileHint, pos:Int = 0, len:Int = -1):Void
   {
      final size:Int = len < 0 ? length - pos : len;
      check(pos, size);
      #if cpp
      untyped __cpp__('hx_mapped_advise((HxMappedFile *){0}, (size_t){1}, (size_t){2}, {3})', handle, pos, size, (hint : Int));
      #end
   }

   /**
      Unmaps the file. Bytes already copied out stay valid.
   **/
   public function close():Void
   {
      #if cpp
      if (handle == null) return;
      untyped __cpp__('hx_mapped_close((HxMappedFile *){0})', handle);
      handle = null;
      #end
   }

   function check(pos:Int, len:Int):Void
   {
      if (!isOpen) throw "MappedFile is closed";
      if (pos < 0 || len < 0 || pos + len > length) throw haxe.io.Error.OutsideBounds;
   }

   function get_isOpen():Bool
   {
      #if cpp
      return handle != null;
      #else
      return false;
      #end
   }

   #if cpp
   static function finalize(file:MappedFile):Void
   {
      file.close();
   }
   #end
}

enum abstract MappedFileHint(Int) to Int
{
   var Sequential = 0;
   var Random = 1;
   var WillNeed = 2;
   var DontNeed = 3;
}
