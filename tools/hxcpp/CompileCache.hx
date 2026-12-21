import sys.FileSystem;

class CompileCache
{
   public static var hasCache = false;
   public static var compileCache:String;
   public static var verifyObjects = true;
   public static var reused = 0;
   public static var compiled = 0;
   public static var repaired = 0;

   static var statsMutex = new sys.thread.Mutex();
   static var usedObjects = new Map<String,Bool>();
   static var usageLoaded:Map<String,Float> = null;

   public static function markUsed(inPath:String)
   {
      if (!hasCache || inPath==null)
         return;
      var rel = relativeToCache(inPath);
      if (rel==null)
         return;
      statsMutex.acquire();
      usedObjects.set(rel, true);
      statsMutex.release();
   }

   static function relativeToCache(inPath:String):String
   {
      var root = haxe.io.Path.normalize(compileCache);
      var path = haxe.io.Path.normalize(inPath);
      if (!StringTools.startsWith(path, root + "/"))
         return null;
      return path.substr(root.length + 1);
   }

   static function usagePath()
   {
      return compileCache + "/usage.txt";
   }

   static function loadUsage():Map<String,Float>
   {
      if (usageLoaded!=null)
         return usageLoaded;
      var result = new Map<String,Float>();
      try
      {
         var path = usagePath();
         if (FileSystem.exists(path))
         {
            for(line in sys.io.File.getContent(path).split("\n"))
            {
               var tab = line.lastIndexOf("\t");
               if (tab<=0)
                  continue;
               var time = Std.parseFloat(line.substr(tab+1));
               if (!Math.isNaN(time))
                  result.set(line.substr(0,tab), time);
            }
         }
      }
      catch(e:Dynamic) { }
      usageLoaded = result;
      return result;
   }

   public static function lastUsed(inPath:String):Float
   {
      var rel = relativeToCache(inPath);
      if (rel==null)
         return 0;
      var time = loadUsage().get(rel);
      return time==null ? 0 : time * 1000.0;
   }

   public static function saveUsage()
   {
      if (!hasCache)
         return;
      statsMutex.acquire();
      var used = [for(key in usedObjects.keys()) key];
      statsMutex.release();
      if (used.length==0)
         return;
      try
      {
         var usage = loadUsage();
         var now = Math.round(Date.now().getTime() / 1000);
         for(key in used)
            usage.set(key, now);
         var lines = new Array<String>();
         for(key in usage.keys())
            if (FileSystem.exists(compileCache + "/" + key))
               lines.push(key + "\t" + usage.get(key));
         lines.sort(function(a,b) return a<b ? -1 : (a>b ? 1 : 0));
         var temp = usagePath() + ".tmp";
         sys.io.File.saveContent(temp, lines.join("\n"));
         if (FileSystem.exists(usagePath()))
            FileSystem.deleteFile(usagePath());
         FileSystem.rename(temp, usagePath());
         usedObjects = new Map<String,Bool>();
      }
      catch(e:Dynamic)
      {
         Log.warn('Could not write the compile cache usage: $e');
      }
   }

   public static function countReused()
   {
      statsMutex.acquire();
      reused++;
      statsMutex.release();
   }

   public static function countCompiled()
   {
      statsMutex.acquire();
      compiled++;
      statsMutex.release();
   }

   public static function countRepaired()
   {
      statsMutex.acquire();
      repaired++;
      statsMutex.release();
   }

   static var times = new Array<{name:String, seconds:Float}>();
   public static var totalSeconds:Float = 0;

   public static function recordTime(inName:String, inSeconds:Float)
   {
      statsMutex.acquire();
      times.push({name: inName, seconds: inSeconds});
      totalSeconds += inSeconds;
      statsMutex.release();
   }

   static var history:Map<String,Float> = null;
   static var historyPath:String = null;

   /**
      Compile times from earlier builds, kept in the obj folder, so the slowest files can start first
      even when they are not the biggest ones (heavy templates and inlined code).
   **/
   public static function loadHistory(inObjDir:String)
   {
      var path = PathManager.combine(inObjDir, "compile-times.txt");
      if (historyPath == path)
         return;
      historyPath = path;
      history = new Map<String,Float>();
      try
      {
         if (FileSystem.exists(path))
            for(line in sys.io.File.getContent(path).split("\n"))
            {
               var tab = line.indexOf("\t");
               if (tab > 0)
               {
                  var seconds = Std.parseFloat(line.substr(0, tab));
                  if (!Math.isNaN(seconds))
                     history.set(line.substr(tab + 1), seconds);
               }
            }
      }
      catch(e:Dynamic) { }
   }

   public static function historyTime(inName:String):Null<Float>
   {
      return history == null ? null : history.get(inName);
   }

   public static function saveHistory()
   {
      if (historyPath == null)
         return;
      statsMutex.acquire();
      for(entry in times)
         history.set(entry.name, entry.seconds);
      statsMutex.release();
      var lines = [for(name in history.keys()) Math.round(history.get(name) * 1000) / 1000 + "\t" + name];
      lines.sort(function(a,b) return a < b ? -1 : (a > b ? 1 : 0));
      try
      {
         var dir = haxe.io.Path.directory(historyPath);
         if (dir != "" && !FileSystem.exists(dir))
            PathManager.mkdir(dir);
         sys.io.File.saveContent(historyPath, lines.join("\n"));
      }
      catch(e:Dynamic) { }
   }

   public static function slowest(inCount:Int):Array<{name:String, seconds:Float}>
   {
      statsMutex.acquire();
      var sorted = times.copy();
      statsMutex.release();
      sorted.sort(function(a,b) return a.seconds < b.seconds ? 1 : (a.seconds > b.seconds ? -1 : 0));
      return sorted.slice(0, inCount);
   }

   public static function timeReport(inCount:Int):String
   {
      var list = slowest(inCount);
      if (list.length == 0)
         return "";
      var lines = ['Compile time: ${Math.round(totalSeconds * 10) / 10}s over ${times.length} files, slowest:'];
      for (entry in list)
         lines.push('  ${Math.round(entry.seconds * 100) / 100}s ${entry.name}');
      return lines.join("\n");
   }

   public static function writeReport(inPath:String, inTarget:String, inThreads:Int)
   {
      statsMutex.acquire();
      var files = times.copy();
      statsMutex.release();
      files.sort(function(a,b) return a.seconds < b.seconds ? 1 : (a.seconds > b.seconds ? -1 : 0));
      var report = {
         target: inTarget,
         threads: inThreads,
         reused: reused,
         compiled: compiled,
         repaired: repaired,
         compileSeconds: Math.round(totalSeconds * 100) / 100,
         files: [for (entry in files) {name: entry.name, seconds: Math.round(entry.seconds * 1000) / 1000}]
      };
      try
      {
         var reports:Array<Dynamic> = [];
         if (FileSystem.exists(inPath))
         {
            var previous:Dynamic = haxe.Json.parse(sys.io.File.getContent(inPath));
            if (Std.isOfType(previous, Array))
               reports = previous;
         }
         reports.push(report);
         var dir = haxe.io.Path.directory(inPath);
         if (dir != "" && !FileSystem.exists(dir))
            PathManager.mkdir(dir);
         sys.io.File.saveContent(inPath, haxe.Json.stringify(reports, null, "  "));
         Log.info('${Log.YELLOW}Build report written to $inPath${Log.NORMAL}');
      }
      catch(e:Dynamic)
      {
         Log.warn('Could not write the build report to $inPath: $e');
      }
   }

   public static function summary():String
   {
      var total = reused + compiled;
      var rate = total == 0 ? 0 : Math.round(reused * 100 / total);
      var text = 'Compile cache: $reused reused, $compiled compiled ($rate% hit)';
      if (repaired > 0)
         text += ', $repaired broken objects rebuilt';
      return text;
   }

   static function readU16(b:haxe.io.Bytes, pos:Int, little:Bool):Int
   {
      return little ? b.get(pos) | (b.get(pos + 1) << 8) : (b.get(pos) << 8) | b.get(pos + 1);
   }

   static function readU32(b:haxe.io.Bytes, pos:Int, little:Bool):Float
   {
      var v:Float = 0;
      for (i in 0...4)
         v = v * 256 + b.get(little ? pos + 3 - i : pos + i);
      return v;
   }

   static function readU64(b:haxe.io.Bytes, pos:Int, little:Bool):Float
   {
      var high = readU32(b, little ? pos + 4 : pos, little);
      var low = readU32(b, little ? pos : pos + 4, little);
      return high * 4294967296.0 + low;
   }

   public static function objectProblem(inPath:String):String
   {
      var size:Float = 0;
      try
      {
         size = FileSystem.stat(inPath).size;
      }
      catch(e:Dynamic)
      {
         return "missing";
      }
      if (size < 16)
         return "empty or truncated";

      var head:haxe.io.Bytes = null;
      try
      {
         var input = sys.io.File.read(inPath, true);
         head = input.read(Std.int(Math.min(size, 64)));
         input.close();
      }
      catch(e:Dynamic)
      {
         return "unreadable";
      }

      var b0 = head.get(0), b1 = head.get(1), b2 = head.get(2), b3 = head.get(3);

      if (b0 == 0x7f && b1 == 0x45 && b2 == 0x4c && b3 == 0x46)
      {
         var is64 = head.get(4) == 2;
         var little = head.get(5) != 2;
         if (head.length < (is64 ? 64 : 52))
            return "truncated ELF header";
         var shoff = is64 ? readU64(head, 0x28, little) : readU32(head, 0x20, little);
         var shentsize = readU16(head, is64 ? 0x3a : 0x2e, little);
         var shnum = readU16(head, is64 ? 0x3c : 0x30, little);
         if (shoff > 0 && shoff + shentsize * shnum > size)
            return "truncated ELF object";
         return null;
      }

      if ((b0 == 0xfe && b1 == 0xed && b2 == 0xfa && (b3 == 0xce || b3 == 0xcf)) ||
          ((b0 == 0xce || b0 == 0xcf) && b1 == 0xfa && b2 == 0xed && b3 == 0xfe) ||
          (b0 == 0xca && b1 == 0xfe && b2 == 0xba && b3 == 0xbe))
         return null;

      if ((b0 == 0x42 && b1 == 0x43 && b2 == 0xc0 && b3 == 0xde) || (b0 == 0xde && b1 == 0xc0 && b2 == 0x17 && b3 == 0x0b))
         return null;

      if (b0 == 0x00 && b1 == 0x61 && b2 == 0x73 && b3 == 0x6d)
         return null;

      if (b0 == 0x00 && b1 == 0x00 && b2 == 0xff && b3 == 0xff)
         return null;

      var machine = b0 | (b1 << 8);
      if (machine == 0x8664 || machine == 0x014c || machine == 0xaa64 || machine == 0x01c4 || machine == 0xa641 || machine == 0x0200)
         return null;

      var allZero = true;
      for (i in 0...head.length)
         if (head.get(i) != 0)
         {
            allZero = false;
            break;
         }
      if (allZero)
         return "filled with zeros";

      return "unknown file type";
   }

   public static function checkObject(inPath:String, inExt:String):Bool
   {
      if (!verifyObjects || !FileSystem.exists(inPath))
         return true;
      var ext = inExt.toLowerCase();
      if (ext != ".o" && ext != ".obj")
         return true;
      var problem = objectProblem(inPath);
      if (problem == null)
         return true;
      Log.warn('Rebuilding broken cached object ($problem): $inPath');
      try
      {
         FileSystem.deleteFile(inPath);
      }
      catch(e:Dynamic) { }
      countRepaired();
      return false;
   }


   public static function init(inDefines:Map<String, String>) : Bool
   {
      compileCache = "";
      hasCache = false;
      verifyObjects = !inDefines.exists("HXCPP_NO_CACHE_VERIFY") && Sys.getEnv("HXCPP_NO_CACHE_VERIFY") == null;

      if (inDefines.exists("HXCPP_COMPILE_CACHE"))
      {
         compileCache = inDefines.get("HXCPP_COMPILE_CACHE");
         compileCache = compileCache.split("\\").join("/");
         // Don't get upset by trailing slash
         while(compileCache.length>1)
         {
            var l = compileCache.length;
            var last = compileCache.substr(l-1);
            if (last=="/")
               compileCache = compileCache.substr(0,l-1);
            else
               break;
         }

         if (!FileSystem.exists(compileCache))
         {
            try{
               PathManager.mkdir(compileCache);
            }
            catch(e:Dynamic)
            {
               Log.error("Could not create compiler cache directory \"" + compileCache + "\"");
            }
         }

         if (FileSystem.exists(compileCache) && FileSystem.isDirectory(compileCache))
         {
            hasCache = true;
         }
         else
         {
            Log.error("Could not find compiler cache \"" + compileCache + "\"");
            //throw "Could not find compiler cache: " + compileCache;
         }
      }


      if (hasCache)
      {
         Log.info("", "\x1b[33;1mUsing compiler cache: " + compileCache + "\x1b[0m");
      }

      return hasCache;
   }


/*
   public static function getPchCacheName(inProject:String,hash:String,header:String, inExt:String)
   {
      var dir = compileCache + "/" + inProject + "/pch" + hash.substr(0,8);
      try
      {
         if (!FileSystem.exists(dir))
            PathManager.mkdir(dir);
      } catch(e:Dynamic) { }
      return dir + "/" + header + inExt;
   }
*/

   public static function getPchDir(inProject:String,hash:String)
   {
      var dir = compileCache + "/" + inProject + "/pch" + hash.substr(0,8);
      try
      {
         if (!FileSystem.exists(dir))
            PathManager.mkdir(dir);
      } catch(e:Dynamic) { }
      return dir;
   }

   public static function getCacheName(inProject:String,hash:String,inExt:String)
   {
      var dir = compileCache + "/" + inProject + "/" + hash.substr(0,2);
      try
      {
         if (!FileSystem.exists(dir))
            PathManager.mkdir(dir);
      } catch(e:Dynamic) { }
      return dir + "/" + hash.substr(2) + inExt;
   }

   public static function clear(inDays:Int,inMB:Int,inLogInfo:Bool,inProject:String)
   {
      try
      {
        var projects = FileSystem.readDirectory(compileCache);
        var deleted = 0;
        var total = 0;
        var t0 = haxe.Timer.stamp();
        var tooOld = Date.now().getTime() - inDays * 24 * 3600 * 1000.0;
        var sizeKB:Float = 0;
        var fileInfo = [];

        for(project in projects)
        {
           if (inProject!=null && inProject!=project)
              continue;
           var projectHasDirs = false;
           var projDir = compileCache + "/" + project;
           if(!FileSystem.isDirectory(projDir))
               continue;
           var dirs = FileSystem.readDirectory(projDir);
           for(dir in dirs)
           {
              var path = projDir + "/" + dir;
              if(!FileSystem.isDirectory(path)) {
                  FileSystem.deleteFile(path);
                  continue;
              }
              if (dir.length!=2 && dir!="lib" && dir.substr(0,3)!="pch" )
              {
                 Log.warn('bad cache name "$dir" found - try manually clearing');
                 continue;
              }
              var dirFiles = FileSystem.readDirectory(path);
              var allDeleted = true;
              for(file in dirFiles)
              {
                 total++;
                 var filename = path + "/" + file;
                 var doDelete = true;
                 if (inDays>0)
                 {
                    var info = FileSystem.stat(filename);
                    var atime = info.atime;
                    var time = atime==null ? info.mtime.getTime() :
                                Math.max(info.atime.getTime(),info.mtime.getTime() );
                    time = Math.max(time, lastUsed(filename));
                    if (time>=tooOld)
                       doDelete = false;
                 }
                 else if (inMB>0)
                 {
                    var info = FileSystem.stat(filename);
                    var atime = info.atime;
                    var time = atime==null ? info.mtime.getTime() :
                                Math.max(info.atime.getTime(),info.mtime.getTime() );
                    time = Math.max(time, lastUsed(filename));
                    fileInfo.push( {filename:filename, time:time, size:info.size } );
                    sizeKB += info.size/1024;
                    doDelete = false;
                 }

                 if (doDelete)
                 {
                    try
                    {
                    FileSystem.deleteFile(filename);
                    deleted++;
                    }
                    catch(e:Dynamic)
                    {
                       Log.warn('Could not delete $filename');
                    }
                 }
                 else
                    allDeleted = false;
              }
              if (allDeleted)
              {
                 try
                 {
                    FileSystem.deleteDirectory(path);
                 }
                 catch(e:Dynamic)
                 {
                    Log.warn('Could not delete directory $path');
                 }
              }
              else
                 projectHasDirs = true;
           }
           if (!projectHasDirs)
           {
              try
              {
                 FileSystem.deleteDirectory(projDir);
              }
              catch(e:Dynamic)
              {
                Log.warn('Could not delete directory $projDir');
              }
           }
        }
          
        if (inMB*1024<sizeKB)
        {
           // newest first
           fileInfo.sort( function(a,b) return a.time > b.time ? -1 : 1 );
           var keepKB:Float = inMB*1024;
           for(info in fileInfo)
           {
              if (keepKB>0)
              {
                 sizeKB -= info.size/1024;
                 keepKB -= info.size/1024;
              }
              else
              {
                 try
                 {
                    FileSystem.deleteFile(info.filename);
                    deleted++;
                 }
                 catch(e:Dynamic)
                 {
                   Log.warn('Could not delete ${info.filename}');
                 }
              }
           }
        }

        var t = haxe.Timer.stamp()-t0;
        var projString = inProject==null ? "" : ' from project $inProject';
        var message = inMB > 0 ?
             'Cache: removed $deleted/$total files$projString, leaving ' + Std.int(sizeKB/1024) + 'MB, in $t seconds' :
             'Cache: removed $deleted/$total files$projString in $t seconds';
        if (inLogInfo)
           Log.info(message);
        else
           Log.v(message);
      }
      catch(error:Dynamic)
      {
         Log.warn("Error cleaning cache: " + error);
      }

   }

   public static function list(inDetails:Bool,inProject:String)
   {
      try
      {
        Sys.println('Cache Directory: $compileCache');
        var t0 = haxe.Timer.stamp();
        var files = new Array<String>();
        var projects = FileSystem.readDirectory(compileCache);
        var size = 0.0;
        var count = 0;

        for(project in projects)
        {
           if (inProject!=null && inProject!=project)
              continue;
           var projSize = size;
           var projCount = count;
           var projDir = compileCache + "/" + project;
           if(!FileSystem.isDirectory(projDir))
               continue;
           var dirs = FileSystem.readDirectory(projDir);
           for(dir in dirs)
           {
              var path = projDir + "/" + dir;
              if(!FileSystem.isDirectory(path))
                  continue;
              var dirFiles = FileSystem.readDirectory(path);
              for(file in dirFiles)
              {
                 var filename = path + "/" + file;
                 var info = FileSystem.stat(filename);
                 if (inDetails)
                 {
                    var atime = info.atime;
                    if (atime==null || atime.getTime()<info.mtime.getTime())
                       atime = info.mtime;
                    Sys.println('$filename : ${info.size} bytes, $atime');
                 }
                 count++;
                 size += info.size;
              }
              //files = files.concat(dirFiles);
           }
           projSize = Std.int( (size - projSize)/1024 );
           projCount = count - projCount;
           Sys.println('Project $project\t: ${projSize}k in $projCount files');
        }

        var k = Std.int(size/1024);
        var t = haxe.Timer.stamp()-t0;
        var projString = inProject==null ? "" : ' in project $inProject';
        Sys.println('Found: ${k}k in $count files$projString in $t seconds');
      }
      catch(error:Dynamic)
      {
         Log.warn("Error accessing cache: " + error);
      }
   }


}


