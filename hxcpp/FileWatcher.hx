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
   Linux and Android (inotify) and macOS (FSEvents) get changes from the system as they happen; other platforms
   compare the folder every `pollInterval` seconds. Call `poll` every frame or on a timer.
**/
#if cpp
@:cppFileCode('
#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#if defined(__APPLE__) && TARGET_OS_OSX
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mutex>
#include <string>
#include <vector>
#include <stdint.h>
#include <stdlib.h>

typedef void (*hx_fse_callback)(const void *, void *, size_t, void *, const uint32_t *, const uint64_t *);

struct hx_fse_context
{
   long version;
   void *info;
   const void *retain;
   const void *release;
   const void *describe;
};

struct hx_fse_calls
{
   void *(*create)(const void *, hx_fse_callback, hx_fse_context *, const void *, uint64_t, double, uint32_t);
   void (*setQueue)(void *, dispatch_queue_t);
   unsigned char (*start)(void *);
   void (*stop)(void *);
   void (*invalidate)(void *);
   void (*release)(void *);
   const void *(*text)(const void *, const char *, uint32_t);
   const void *(*array)(const void *, const void **, long, const void *);
   const void *arrayCallbacks;
   void (*releaseObject)(const void *);
   bool ready;
};

static const hx_fse_calls &hx_fse()
{
   static hx_fse_calls calls = { 0 };
   static bool loaded = false;
   if (loaded) return calls;
   loaded = true;
   void *lib = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
   if (!lib) return calls;
   *(void **)&calls.create = dlsym(lib, "FSEventStreamCreate");
   *(void **)&calls.setQueue = dlsym(lib, "FSEventStreamSetDispatchQueue");
   *(void **)&calls.start = dlsym(lib, "FSEventStreamStart");
   *(void **)&calls.stop = dlsym(lib, "FSEventStreamStop");
   *(void **)&calls.invalidate = dlsym(lib, "FSEventStreamInvalidate");
   *(void **)&calls.release = dlsym(lib, "FSEventStreamRelease");
   *(void **)&calls.text = dlsym(lib, "CFStringCreateWithCString");
   *(void **)&calls.array = dlsym(lib, "CFArrayCreate");
   calls.arrayCallbacks = dlsym(lib, "kCFTypeArrayCallBacks");
   *(void **)&calls.releaseObject = dlsym(lib, "CFRelease");
   calls.ready = calls.create && calls.setQueue && calls.start && calls.stop && calls.invalidate && calls.release && calls.text && calls.array && calls.arrayCallbacks && calls.releaseObject;
   return calls;
}

struct hx_watch_stream
{
   std::mutex lock;
   std::vector<std::string> changes;
   std::string root;
   std::string pending;
   void *stream;
   dispatch_queue_t queue;
   bool lost;
};

static void hx_watch_event(const void *, void *info, size_t count, void *paths, const uint32_t *flags, const uint64_t *)
{
   hx_watch_stream *watch = (hx_watch_stream *)info;
   char **list = (char **)paths;
   std::lock_guard<std::mutex> guard(watch->lock);
   for (size_t i = 0; i < count; i++)
   {
      if (flags[i] & (0x1 | 0x2 | 0x4 | 0x20))
      {
         watch->lost = true;
         continue;
      }
      std::string path(list[i]);
      if (path.size() <= watch->root.size() || path.compare(0, watch->root.size(), watch->root) != 0) continue;
      std::string entry((flags[i] & 0x20000) ? "d" : "f");
      entry += path.substr(watch->root.size() + 1);
      if (watch->changes.empty() || watch->changes.back() != entry) watch->changes.push_back(entry);
      if (watch->changes.size() > 65536)
      {
         watch->changes.clear();
         watch->lost = true;
      }
   }
}

static void *hx_watch_open(const char *path, double latency)
{
   const hx_fse_calls &calls = hx_fse();
   if (!calls.ready) return NULL;
   char *resolved = realpath(path, NULL);
   if (!resolved) return NULL;
   hx_watch_stream *watch = new hx_watch_stream();
   watch->root = resolved;
   watch->stream = NULL;
   watch->queue = NULL;
   watch->lost = false;
   free(resolved);
   const void *text = calls.text(NULL, watch->root.c_str(), 0x08000100);
   if (text)
   {
      const void *folders = calls.array(NULL, &text, 1, calls.arrayCallbacks);
      hx_fse_context context = { 0, watch, NULL, NULL, NULL };
      if (folders)
      {
         watch->stream = calls.create(NULL, hx_watch_event, &context, folders, 0xFFFFFFFFFFFFFFFFULL, latency, 0x2 | 0x4 | 0x10);
         calls.releaseObject(folders);
      }
      calls.releaseObject(text);
   }
   if (watch->stream)
   {
      watch->queue = dispatch_queue_create("hxcpp.FileWatcher", NULL);
      calls.setQueue(watch->stream, watch->queue);
      if (calls.start(watch->stream)) return watch;
      calls.invalidate(watch->stream);
      calls.release(watch->stream);
      dispatch_release(watch->queue);
   }
   delete watch;
   return NULL;
}

static const char *hx_watch_next(void *handle)
{
   hx_watch_stream *watch = (hx_watch_stream *)handle;
   std::lock_guard<std::mutex> guard(watch->lock);
   if (watch->lost)
   {
      watch->lost = false;
      watch->changes.clear();
      return "*";
   }
   if (watch->changes.empty()) return NULL;
   watch->pending.clear();
   for (size_t i = 0; i < watch->changes.size(); i++)
   {
      if (i > 0) watch->pending.push_back(10);
      watch->pending += watch->changes[i];
   }
   watch->changes.clear();
   return watch->pending.c_str();
}

static void hx_watch_stop_nothing(void *) {}

static void hx_watch_stop(void *handle)
{
   hx_watch_stream *watch = (hx_watch_stream *)handle;
   const hx_fse_calls &calls = hx_fse();
   calls.stop(watch->stream);
   calls.invalidate(watch->stream);
   dispatch_sync_f(watch->queue, NULL, hx_watch_stop_nothing);
   calls.release(watch->stream);
   dispatch_release(watch->queue);
   delete watch;
}
#else
static void *hx_watch_open(const char *, double) { return NULL; }
static const char *hx_watch_next(void *) { return NULL; }
static void hx_watch_stop(void *) {}
#endif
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
   #if cpp
   var stream:cpp.RawPointer<cpp.Void> = null;
   #end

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
      stream = untyped __cpp__('hx_watch_open({0}.utf8_str(), 0.05)', this.root);
      native = stream != null;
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
      if (streaming()) readStream(changes);
      else if (native) readNative(changes);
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
      if (stream != null) untyped __cpp__('hx_watch_stop({0})', stream);
      stream = null;
      #end
      fd = -1;
      native = false;
      folders.clear();
      snapshot.clear();
   }

   function streaming():Bool
   {
      #if cpp
      return stream != null;
      #else
      return false;
      #end
   }

   function readStream(changes:Map<String, FileChangeKind>):Void
   {
      #if cpp
      final text:String = untyped __cpp__('::String::create(hx_watch_next({0}))', stream);
      if (text != null && text.length > 0) applyStream(text, changes);
      #end
   }

   function applyStream(text:String, changes:Map<String, FileChangeKind>):Void
   {
      if (text == '*')
      {
         nextScan = 0;
         compare(changes);
         return;
      }
      for (line in text.split('\n'))
      {
         if (line.length < 2) continue;
         final path:String = line.substr(1);
         if (!recursive && path.indexOf('/') >= 0) continue;
         if (line.charAt(0) == 'd') checkFolder(path, changes);
         else
            checkFile(path, changes, true);
      }
   }

   function stampOf(path:String):Null<String>
   {
      #if sys
      try
      {
         final target:String = full(path);
         if (!sys.FileSystem.exists(target) || sys.FileSystem.isDirectory(target)) return null;
         final stat = sys.FileSystem.stat(target);
         return stat.mtime.getTime() + ':' + stat.size;
      }
      catch (_:Dynamic) {}
      #end
      return null;
   }

   function checkFile(path:String, changes:Map<String, FileChangeKind>, touched:Bool = false):Void
   {
      final known:Bool = snapshot.exists(path);
      final stamp:Null<String> = stampOf(path);
      if (stamp == null)
      {
         if (!known) return;
         snapshot.remove(path);
         mark(changes, path, Removed);
         return;
      }
      if (known && !touched && snapshot.get(path) == stamp) return;
      snapshot.set(path, stamp);
      mark(changes, path, known ? Changed : Added);
   }

   function checkFolder(path:String, changes:Map<String, FileChangeKind>):Void
   {
      #if sys
      final prefix:String = path + '/';
      for (name in [for (key in snapshot.keys()) if (StringTools.startsWith(key, prefix)) key])
         checkFile(name, changes);
      if (!recursive) return;
      final pending:Array<String> = [path];
      while (pending.length > 0)
      {
         final folder:String = pending.pop();
         final names:Array<String> = try sys.FileSystem.readDirectory(full(folder)) catch (_:Dynamic) [];
         for (name in names)
         {
            final child:String = join(folder, name);
            if (try sys.FileSystem.isDirectory(full(child)) catch (_:Dynamic) false) pending.push(child);
            else
               checkFile(child, changes);
         }
      }
      #end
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
