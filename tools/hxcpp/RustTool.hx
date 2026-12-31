import haxe.io.Bytes;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File in SysFile;

using StringTools;

class RustTool
{
   static inline var OLDEST_MINOR = 77;

   static var mExe:String = null;
   static var mVersion:String = null;
   static var mTarget:String = null;

   public static function isRust(inName:String):Bool
   {
      return inName.toLowerCase().endsWith(".rs");
   }

   public static function getTarget(inDefines:Map<String,String>):String
   {
      if (inDefines.exists("HXCPP_RUST_TARGET"))
         return inDefines.get("HXCPP_RUST_TARGET");
      var arm64 = inDefines.exists("HXCPP_ARM64");
      var arm = inDefines.exists("HXCPP_ARMV7") || inDefines.exists("HXCPP_ARMV7S");
      var x64 = inDefines.exists("HXCPP_X86_64") || inDefines.exists("HXCPP_M64");
      var toolchain = inDefines.get("toolchain");
      if (toolchain==null)
         return null;
      return switch(Path.withoutDirectory(toolchain))
      {
         case "android":
            arm64 ? "aarch64-linux-android" : arm ? "armv7-linux-androideabi" :
               inDefines.exists("HXCPP_X86_64") ? "x86_64-linux-android" : inDefines.exists("HXCPP_X86") ? "i686-linux-android" : null;
         case "iphoneos": arm ? null : "aarch64-apple-ios";
         case "iphonesim": arm64 ? "aarch64-apple-ios-sim" : x64 ? "x86_64-apple-ios" : null;
         case "mac", "macos": arm64 ? "aarch64-apple-darwin" : x64 ? "x86_64-apple-darwin" : null;
         case "msvc": inDefines.exists("winrt") ? null : arm64 ? "aarch64-pc-windows-msvc" : x64 ? "x86_64-pc-windows-msvc" : "i686-pc-windows-msvc";
         case "mingw": x64 ? "x86_64-pc-windows-gnu" : "i686-pc-windows-gnu";
         case "linux": arm64 ? "aarch64-unknown-linux-gnu" : arm ? "armv7-unknown-linux-gnueabihf" : x64 ? "x86_64-unknown-linux-gnu" : "i686-unknown-linux-gnu";
         default: null;
      }
   }

   public static function setup(ioDefines:Map<String,String>):Void
   {
      ioDefines.remove("HXCPP_RUST");
      if (ioDefines.exists("HXCPP_NO_RUST") || Sys.getEnv("HXCPP_NO_RUST")!=null)
         return;
      var target = getTarget(ioDefines);
      if (target==null)
      {
         Log.v("Rust: no target for this platform");
         return;
      }
      if (!findCompiler())
      {
         Log.v("Rust: rustc was not found");
         return;
      }
      if (!isInstalled(target) && !install(target, ioDefines))
      {
         Log.info('Rust can not make code for $target here, "rustup target add $target" installs it');
         return;
      }
      mTarget = target;
      ioDefines.set("HXCPP_RUST", target);
      Log.v('Rust: $mVersion for $target');
   }

   static function findCompiler():Bool
   {
      if (mExe!=null)
         return mExe!="";
      mExe = "";
      var windows = Sys.systemName()=="Windows";
      var home = Sys.getEnv(windows ? "USERPROFILE" : "HOME");
      var places = [Sys.getEnv("RUSTC"), "rustc"];
      if (Sys.getEnv("CARGO_HOME")!=null)
         places.push(Sys.getEnv("CARGO_HOME") + "/bin/rustc" + (windows ? ".exe" : ""));
      if (home!=null)
         places.push(home + "/.cargo/bin/rustc" + (windows ? ".exe" : ""));
      var number = ~/^rustc (\d+)\.(\d+)/;
      for(place in places)
      {
         if (place==null || place=="" || (place.indexOf("/")>=0 && !FileSystem.exists(place)))
            continue;
         var text = ask(place, ["--version"]);
         if (text==null || !number.match(text))
            continue;
         if (Std.parseInt(number.matched(1))==1 && Std.parseInt(number.matched(2))<OLDEST_MINOR)
         {
            Log.info('$text is too old for the Rust files, 1.$OLDEST_MINOR or newer is needed');
            continue;
         }
         mExe = place;
         mVersion = text;
         return true;
      }
      return false;
   }

   static function ask(inExe:String, inArgs:Array<String>):String
   {
      try
      {
         var process = new sys.io.Process(inExe, inArgs);
         var text = process.stdout.readAll().toString().trim();
         process.stderr.readAll();
         var code = process.exitCode();
         process.close();
         return code==0 ? text : null;
      }
      catch(e:Dynamic)
      {
         return null;
      }
   }

   static function isInstalled(inTarget:String):Bool
   {
      var dir = ask(mExe, ["--print", "target-libdir", "--target", inTarget]);
      if (dir==null || !FileSystem.exists(dir))
         return false;
      for(name in FileSystem.readDirectory(dir))
         if (name.startsWith("libcore") && name.endsWith(".rlib"))
            return true;
      return false;
   }

   static function install(inTarget:String, inDefines:Map<String,String>):Bool
   {
      if (inDefines.exists("HXCPP_NO_RUST_INSTALL") || ask("rustup", ["--version"])==null)
         return false;
      Log.info('Installing the $inTarget target of Rust');
      if (ask("rustup", ["target", "add", inTarget])==null)
         return false;
      return isInstalled(inTarget);
   }

   public static function getSources(inRoot:String):Array<String>
   {
      var result = new Array<String>();
      function search(dir:String)
      {
         var names = FileSystem.readDirectory(dir=="" ? "." : dir);
         names.sort(Reflect.compare);
         for(name in names)
         {
            var path = dir=="" ? name : dir + "/" + name;
            if (FileSystem.isDirectory(path))
            {
               if (name!="target" && !name.startsWith("."))
                  search(path);
            }
            else if (isRust(name))
               result.push(path);
         }
      }
      var dir = Path.directory(inRoot);
      if (dir=="" || FileSystem.exists(dir))
         search(dir);
      return result;
   }

   static function getCrate(inName:String):String
   {
      var path = new Path(inName);
      var name = path.file;
      if ((name=="lib" || name=="main" || name=="mod") && path.dir!=null)
      {
         var parts = path.dir.split("\\").join("/").split("/").filter(function(part) return part!="" && part!="." && part!=".." && part!="src");
         if (parts.length>0)
            name = parts.pop();
      }
      return "hx_" + ~/[^A-Za-z0-9_]/g.replace(name, "_");
   }

   public static function getArgs(inFile:File):Array<String>
   {
      if (mTarget==null)
         Log.error('"${inFile.mName}" is a Rust file. Put <setup name="rust" /> before it and add it only if="HXCPP_RUST"');
      var args = ["--crate-type", "staticlib", "--crate-name", getCrate(inFile.mName), "--edition", "2021", "--target", mTarget,
         "-C", "opt-level=3", "-C", "panic=abort", "-C", "lto=fat", "-C", "codegen-units=1", "-C", "metadata=" + haxe.crypto.Md5.encode(mVersion)];
      if (mTarget.startsWith("armv7"))
         args = args.concat(["-C", "target-feature=+neon"]);
      return args.concat(inFile.mCompilerFlags);
   }

   public static function compile(inFile:File, inArgs:Array<String>, inObject:String):Int
   {
      var archive = inObject + ".a";
      var code = ProcessManager.runCompileProcess(mExe, inArgs.concat(["-A", "warnings", "-o", archive, Path.normalize(inFile.mDir + inFile.mName)]), null);
      if (code==0)
      {
         try
         {
            SysFile.saveBytes(inObject, extract(SysFile.getBytes(archive), archive));
         }
         catch(e:Dynamic)
         {
            Log.warn('Could not read what rustc made from ${inFile.mName}: $e');
            code = 1;
         }
      }
      if (FileSystem.exists(archive))
         FileSystem.deleteFile(archive);
      return code;
   }

   static function extract(inArchive:Bytes, inPath:String):Bytes
   {
      if (inArchive.length<8 || inArchive.getString(0,8)!="!<arch>\n")
         throw "it is not a static library";
      var found:Bytes = null;
      var names:Bytes = null;
      var position = 8;
      while(position + 60 <= inArchive.length)
      {
         var name = inArchive.getString(position,16).rtrim();
         var size = Std.parseInt(inArchive.getString(position+48,10).trim());
         var start = position + 60;
         position = start + size + (size & 1);
         if (name=="//")
         {
            names = inArchive.sub(start,size);
            continue;
         }
         if (name=="/" || name=="/SYM64/" || name.startsWith("__.SYMDEF"))
            continue;
         if (name.startsWith("#1/"))
         {
            var length = Std.parseInt(name.substr(3));
            name = inArchive.getString(start,length).split("\x00")[0];
            start += length;
            size -= length;
         }
         else if (name.startsWith("/") && names!=null)
         {
            var from = Std.parseInt(name.substr(1));
            var end = from;
            while(end<names.length && names.get(end)!="\n".code && names.get(end)!=0)
               end++;
            name = names.getString(from,end-from);
         }
         if (name.endsWith("/"))
            name = name.substr(0,name.length-1);
         if (name.indexOf(".rcgu.o")<0 || name.startsWith("compiler_builtins"))
            continue;
         if (found!=null)
            throw "it has more than one object, only #![no_std] crates in one piece can be used";
         found = inArchive.sub(start,size);
      }
      if (found==null)
         throw "it has no object";
      return found;
   }
}
