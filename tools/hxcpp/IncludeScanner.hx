import haxe.crypto.Md5;
import haxe.io.Path;
import sys.FileSystem;

typedef ScannedFile =
{
   var hash:String;
   var quoted:Array<String>;
   var angled:Array<String>;
   var computed:Bool;
}

class IncludeScanner
{
   static var scanned = new Map<String,ScannedFile>();
   static var present = new Map<String,Bool>();
   static var headers = new Map<String,Array<String>>();
   static var scanners = new Map<String,IncludeScanner>();

   static var headerExtensions = ["h", "hh", "hpp", "hxx", "h++", "inc", "inl", "ipp", "tcc", "def", "tbl"];

   var dirs:Array<String>;
   var forced:Array<String>;
   var resolved:Map<String,Array<String>>;

   function new(inDirs:Array<String>, inForced:Array<String>)
   {
      dirs = inDirs;
      forced = inForced;
      resolved = new Map<String,Array<String>>();
   }

   public static function forArgs(inArgs:Array<String>):IncludeScanner
   {
      var dirs = new Array<String>();
      var forced = new Array<String>();
      var i = 0;
      while(i<inArgs.length)
      {
         var arg = inArgs[i++];
         var found:String = null;
         for(name in ["-I", "/I", "-isystem", "-iquote", "-idirafter"])
         {
            if (arg==name)
            {
               found = i<inArgs.length ? inArgs[i++] : null;
               break;
            }
            if (StringTools.startsWith(arg, name))
            {
               found = arg.substr(name.length);
               break;
            }
         }
         if (found!=null)
         {
            var dir = absolute(StringTools.trim(found));
            if (dirs.indexOf(dir)<0)
               dirs.push(dir);
         }
         else if (arg=="-include" && i<inArgs.length)
            forced.push(inArgs[i++]);
         else if (StringTools.startsWith(arg, "/FI") || StringTools.startsWith(arg, "-FI"))
            forced.push(arg.substr(3));
      }

      var key = dirs.join("\n") + "\n\n" + forced.join("\n");
      var scanner = scanners.get(key);
      if (scanner==null)
      {
         scanner = new IncludeScanner(dirs, forced);
         scanners.set(key, scanner);
      }
      return scanner;
   }

   static function absolute(inPath:String):String
   {
      if (!PathManager.isAbsolute(inPath))
         inPath = Sys.getCwd() + "/" + inPath;
      return Path.removeTrailingSlashes(Path.normalize(inPath));
   }

   static function exists(inPath:String):Bool
   {
      var known = present.get(inPath);
      if (known==null)
      {
         known = FileSystem.exists(inPath) && !FileSystem.isDirectory(inPath);
         present.set(inPath, known);
      }
      return known;
   }

   public static function parse(inContent:String):ScannedFile
   {
      var quoted = new Array<String>();
      var angled = new Array<String>();
      var computed = false;
      for(word in ["include", "import", "incbin", "embed"])
      {
         var pos = inContent.indexOf(word);
         while(pos>=0)
         {
            var end = pos + word.length;
            if (startsDirective(inContent, pos, word))
            {
               if (inContent.substr(end, 5)=="_next")
                  end += 5;
               while(isBlank(inContent.charCodeAt(end)))
                  end++;
               var open = inContent.charCodeAt(end);
               if (open=='"'.code || open=="<".code)
               {
                  var close = inContent.indexOf(open=='"'.code ? '"' : ">", end+1);
                  var line = inContent.indexOf("\n", end+1);
                  if (close>end+1 && (line<0 || close<line))
                  {
                     var name = inContent.substring(end+1, close);
                     var list = open=='"'.code ? quoted : angled;
                     if (list.indexOf(name)<0)
                        list.push(name);
                     end = close;
                  }
               }
               else if (word=="include" && isName(open))
                  computed = true;
            }
            pos = inContent.indexOf(word, end);
         }
      }
      return { hash:Md5.encode(inContent), quoted:quoted, angled:angled, computed:computed };
   }

   static function startsDirective(inContent:String, inPos:Int, inWord:String):Bool
   {
      var i = inPos-1;
      while(i>=0 && isBlank(inContent.charCodeAt(i)))
         i--;
      if (i<0)
         return false;
      var code = inContent.charCodeAt(i);
      if (inWord=="incbin")
         return code==".".code;
      return code=="#".code || (code=="%".code && inWord=="include");
   }

   static inline function isBlank(inCode:Null<Int>):Bool
      return inCode==" ".code || inCode=="\t".code;

   static inline function isName(inCode:Null<Int>):Bool
      return inCode=="_".code || (inCode>="A".code && inCode<="Z".code) || (inCode>="a".code && inCode<="z".code);

   static function scan(inPath:String):ScannedFile
   {
      var info = scanned.get(inPath);
      if (info==null)
      {
         info = parse(sys.io.File.getContent(inPath));
         scanned.set(inPath, info);
      }
      return info;
   }

   static function headersIn(inDir:String):Array<String>
   {
      var list = headers.get(inDir);
      if (list==null)
      {
         list = [];
         if (FileSystem.exists(inDir) && FileSystem.isDirectory(inDir))
         {
            var names = FileSystem.readDirectory(inDir);
            names.sort(function(a,b) return a<b ? -1 : (a>b ? 1 : 0));
            for(name in names)
            {
               var ext = Path.extension(name).toLowerCase();
               if (headerExtensions.indexOf(ext)>=0 && exists(inDir + "/" + name))
                  list.push(inDir + "/" + name);
            }
         }
         headers.set(inDir, list);
      }
      return list;
   }

   function resolve(inName:String, inFrom:String):Array<String>
   {
      var key = inFrom + "\n" + inName;
      var result = resolved.get(key);
      if (result!=null)
         return result;

      result = [];
      if (PathManager.isAbsolute(inName))
      {
         if (exists(Path.normalize(inName)))
            result.push(Path.normalize(inName));
      }
      else
      {
         var places = inFrom==null ? dirs : [inFrom].concat(dirs);
         for(place in places)
         {
            var path = Path.normalize(place + "/" + inName);
            if (exists(path) && result.indexOf(path)<0)
               result.push(path);
         }
      }
      resolved.set(key, result);
      return result;
   }

   public function hash(inPath:String):String
   {
      var visited = new Map<String,Bool>();
      var pending = new Array<String>();
      var hashes = new Array<String>();

      function add(path:String)
      {
         if (!visited.exists(path))
         {
            visited.set(path, true);
            pending.push(path);
         }
      }

      var root = absolute(inPath);
      visited.set(root, true);
      pending.push(root);
      for(name in forced)
         for(path in resolve(name, Path.normalize(Sys.getCwd())))
            add(path);

      while(pending.length>0)
      {
         var path = pending.pop();
         var info = scan(path);
         if (path!=root)
            hashes.push(Path.withoutDirectory(path) + info.hash);
         var from = Path.directory(path);
         for(name in info.quoted)
            for(target in resolve(name, from))
               add(target);
         for(name in info.angled)
            for(target in resolve(name, null))
               add(target);
         if (info.computed)
         {
            for(header in headersIn(from))
               add(header);
            for(dir in dirs)
               for(header in headersIn(dir))
                  add(header);
         }
      }
      return Md5.encode(hashes.join("\n"));
   }
}
