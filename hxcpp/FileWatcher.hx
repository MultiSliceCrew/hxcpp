package hxcpp;

import haxe.io.Bytes;

enum abstract FileChangeKind(Int) to Int
{
   var Added = 0;
   var Changed = 1;
   var Removed = 2;
}

typedef FileChange =
{
   /**
      The path of the file, relative to the watched folder, with `/` separators.
   **/
   var path:String;

   var kind:FileChangeKind;
}

/**
   Watches a folder for added, changed and removed files without blocking.
   Linux and Android get changes from the system (inotify) as they happen; other platforms compare
   the folder every `pollInterval` seconds. Call `poll` every frame or on a timer.
**/
#if cpp
@:cppFileCode('
#if defined(__linux__) || defined(__ANDROID__)
#include <sys/inotify.h>
#include <unistd.h>
static int hx_watch_init() { return inotify_init1(IN_NONBLOCK | IN_CLOEXEC); }
static int hx_watch_add(int fd, const char *path, int mask) { return inotify_add_watch(fd, path, (uint32_t)mask); }
static int hx_watch_read(int fd, char *buffer, int size) { return (int)read(fd, buffer, (size_t)size); }
static void hx_watch_close(int fd) { close(fd); }
#else
static int hx_watch_init() { return -1; }
static int hx_watch_add(int, const char *, int) { return -1; }
static int hx_watch_read(int, char *, int) { return -1; }
static void hx_watch_close(int) {}
#endif
')
#end
class FileWatcher
{
   static inline final EV_MODIFY:Int = 0x2;
   static inline final EV_CLOSE_WRITE:Int = 0x8;
   static inline final EV_MOVED_FROM:Int = 0x40;
   static inline final EV_MOVED_TO:Int = 0x80;
   static inline final EV_CREATE:Int = 0x100;
   static inline final EV_DELETE:Int = 0x200;
   static inline final EV_DELETE_SELF:Int = 0x400;
   static inline final EV_Q_OVERFLOW:Int = 0x4000;
   static inline final EV_IGNORED:Int = 0x8000;
   static inline final EV_ISDIR:Int = 0x40000000;
   static inline final WATCH_MASK:Int = EV_MODIFY | EV_CLOSE_WRITE | EV_MOVED_FROM | EV_MOVED_TO | EV_CREATE | EV_DELETE | EV_DELETE_SELF;

   /**
      The watched folder.
   **/
   public var root(default, null):String;

   /**
      True when subfolders are watched too.
   **/
   public var recursive(default, null):Bool;

   /**
      True when the system reports changes; false when the folder is compared on a timer.
   **/
   public var native(default, null):Bool = false;

   /**
      Seconds between folder comparisons when `native` is false.
   **/
   public var pollInterval:Float = 1.0;

   /**
      Names that are never reported, such as editor swap files. A name matches when it ends with one of these.
   **/
   public var ignoreSuffixes:Array<String> = ['~', '.swp', '.tmp', '.part'];

   var fd:Int = -1;
   var folders:Map<Int, String> = [];
   var buffer:Null<Bytes> = null;
   var snapshot:Map<String, String> = [];
   var nextScan:Float = 0;

   public function new(root:String, recursive:Bool = true)
   {
      this.root = haxe.io.Path.removeTrailingSlashes(root);
      this.recursive = recursive;
      #if cpp
      fd = untyped __cpp__('hx_watch_init()');
      if (fd >= 0)
      {
         native = true;
         buffer = Bytes.alloc(64 * 1024);
         addFolder('');
         return;
      }
      #end
      #if sys
      snapshot = scan();
      nextScan = haxe.Timer.stamp() + pollInterval;
      #end
   }

   /**
      Returns the changes since the last call, at most one entry per file. Never blocks.
   **/
   public function poll():Array<FileChange>
   {
      final changes:Map<String, FileChangeKind> = [];
      if (native) readNative(changes);
      else
         compare(changes);
      return [
         for (path => kind in changes)
            if (!ignored(path)) {path: path, kind: kind}
      ];
   }

   /**
      Stops watching.
   **/
   public function close():Void
   {
      #if cpp
      if (fd >= 0) untyped __cpp__('hx_watch_close({0})', fd);
      #end
      fd = -1;
      native = false;
      folders.clear();
      snapshot.clear();
   }

   function ignored(path:String):Bool
   {
      for (suffix in ignoreSuffixes)
         if (StringTools.endsWith(path, suffix)) return true;
      return false;
   }

   function full(relative:String):String
   {
      return relative.length == 0 ? root : root + '/' + relative;
   }

   static function join(folder:String, name:String):String
   {
      return folder.length == 0 ? name : folder + '/' + name;
   }

   function addFolder(relative:String):Void
   {
      #if cpp
      final path:String = full(relative);
      final wd:Int = untyped __cpp__('hx_watch_add({0}, {1}.utf8_str(), {2})', fd, path, WATCH_MASK);
      if (wd < 0) return;
      folders.set(wd, relative);
      if (!recursive) return;
      try
      {
         for (name in sys.FileSystem.readDirectory(path))
            if (sys.FileSystem.isDirectory(path + '/' + name)) addFolder(join(relative, name));
      }
      catch (_:Dynamic) {}
      #end
   }

   function readNative(changes:Map<String, FileChangeKind>):Void
   {
      #if cpp
      final data:Bytes = buffer;
      while (fd >= 0)
      {
         final raw = data.getData();
         final count:Int = untyped __cpp__('hx_watch_read({0}, {1}->getBase(), {2})', fd, raw, data.length);
         if (count <= 0) break;
         var pos:Int = 0;
         while (pos + 16 <= count)
         {
            final wd:Int = data.getInt32(pos);
            final mask:Int = data.getInt32(pos + 4);
            final nameLength:Int = data.getInt32(pos + 12);
            var name:String = '';
            if (nameLength > 0)
            {
               var end:Int = pos + 16;
               while (end < pos + 16 + nameLength && data.get(end) != 0)
                  end++;
               name = data.getString(pos + 16, end - pos - 16);
            }
            pos += 16 + nameLength;
            handleEvent(wd, mask, name, changes);
         }
      }
      #end
   }

   function handleEvent(wd:Int, mask:Int, name:String, changes:Map<String, FileChangeKind>):Void
   {
      if (mask & EV_Q_OVERFLOW != 0)
      {
         rescanAll(changes);
         return;
      }
      if (mask & EV_IGNORED != 0)
      {
         folders.remove(wd);
         return;
      }
      final folder:Null<String> = folders.get(wd);
      if (folder == null || name.length == 0) return;
      final path:String = join(folder, name);
      final isDir:Bool = mask & EV_ISDIR != 0;

      if (mask & (EV_CREATE | EV_MOVED_TO) != 0)
      {
         if (isDir)
         {
            if (recursive)
            {
               addFolder(path);
               addTree(path, changes);
            }
         }
         else
            mark(changes, path, Added);
      }
      else if (mask & (EV_DELETE | EV_MOVED_FROM) != 0)
      {
         if (!isDir) mark(changes, path, Removed);
      }
      else if (mask & (EV_MODIFY | EV_CLOSE_WRITE) != 0)
      {
         if (!isDir) mark(changes, path, Changed);
      }
   }

   static function mark(changes:Map<String, FileChangeKind>, path:String, kind:FileChangeKind):Void
   {
      final previous:Null<FileChangeKind> = changes.get(path);
      if (previous == Added && kind == Changed) return;
      if (previous == Added && kind == Removed)
      {
         changes.remove(path);
         return;
      }
      if (previous == Removed && kind == Added)
      {
         changes.set(path, Changed);
         return;
      }
      changes.set(path, kind);
   }

   function addTree(relative:String, changes:Map<String, FileChangeKind>):Void
   {
      #if sys
      try
      {
         final path:String = full(relative);
         for (name in sys.FileSystem.readDirectory(path))
         {
            final child:String = join(relative, name);
            if (sys.FileSystem.isDirectory(path + '/' + name)) addTree(child, changes);
            else
               mark(changes, child, Added);
         }
      }
      catch (_:Dynamic) {}
      #end
   }

   function rescanAll(changes:Map<String, FileChangeKind>):Void
   {
      #if sys
      for (path => _ in scan())
         mark(changes, path, Changed);
      #end
   }

   function compare(changes:Map<String, FileChangeKind>):Void
   {
      #if sys
      final time:Float = haxe.Timer.stamp();
      if (time < nextScan) return;
      nextScan = time + pollInterval;
      final current:Map<String, String> = scan();
      for (path => stamp in current)
      {
         final old:Null<String> = snapshot.get(path);
         if (old == null) changes.set(path, Added);
         else if (old != stamp) changes.set(path, Changed);
      }
      for (path in snapshot.keys())
         if (!current.exists(path)) changes.set(path, Removed);
      snapshot = current;
      #end
   }

   function scan():Map<String, String>
   {
      final result:Map<String, String> = [];
      #if sys
      final pending:Array<String> = [''];
      while (pending.length > 0)
      {
         final relative:String = pending.pop();
         final path:String = full(relative);
         final names:Array<String> = try sys.FileSystem.readDirectory(path) catch (_:Dynamic) [];
         for (name in names)
         {
            final child:String = join(relative, name);
            final childPath:String = path + '/' + name;
            try
            {
               if (sys.FileSystem.isDirectory(childPath))
               {
                  if (recursive) pending.push(child);
                  continue;
               }
               final stat = sys.FileSystem.stat(childPath);
               result.set(child, stat.mtime.getTime() + ':' + stat.size);
            }
            catch (_:Dynamic) {}
         }
      }
      #end
      return result;
   }
}
