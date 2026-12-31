import haxe.crypto.Md5;
import haxe.io.Path;
import sys.FileSystem;
#if haxe4
import sys.thread.Mutex;
#elseif cpp
import cpp.vm.Mutex;
#else
import neko.vm.Mutex;
#end

using StringTools;

private class FlagInfo
{
   var flag:String;
   var tag:String;
   public function new(inFlag:String, inTag:String)
   {
      flag = inFlag;
      tag = inTag;
   }
   public function add(args:Array<String>, inFilter:Array<String>)
   {
      var allowSpace = inFilter.indexOf("nvcc")<0;
      if ((tag==""&&allowSpace) || inFilter.indexOf(tag)>=0)
         args.push(flag);
   }
   public function toString():String
   {
      if (tag=="")
         return flag;
      else
         return '$flag($tag)';
   }
}

enum Language {
   C;
   Cxx;
   ObjC;
   ObjCxx;
}

class Compiler
{
   private var mFlags:Array<FlagInfo>;
   public var mCFlags:Array<String>;
   public var mNvccFlags:Array<String>;
   public var mMMFlags:Array<String>;
   public var mCPPFlags:Array<String>;
   public var mOBJCFlags:Array<String>;
   public var mPCHFlags:Array<String>;
   public var mAsmFlags:Array<String>;
   public var mAddGCCIdentity:Bool;
   public var mExe:String;
   public var mAsmExe:String;
   public var mOutFlag:String;
   public var mObjDir:String;
   public var mRelObjDir:String;
   public var mExt:String;

   public var mPCHExt:String;
   public var mPCHCreate:String;
   public var mPCHUse:String;
   public var mPCHFilename:String;
   public var mPCH:String;

   public var mRcExe:String;
   public var mRcExt:String;
   public var mRcFlags:Array<String>;

   public var mGetCompilerVersion:String;
   public var mCompilerVersion:String;
   public var mCompilerVersionString:String;
   public var mCached:Bool;

   public var mID:String;

   //testing...
   public var useCacheInPlace = true;
   static inline var CLANG_PCH_CONTENT_CHECK = "-fpch-validate-input-files-content";
   //public var useCacheInPlace = false;

   public function new(inID,inExe:String)
   {
      mFlags = [];
      mCFlags = [];
      mNvccFlags = [];
      mCPPFlags = [];
      mOBJCFlags = [];
      mMMFlags = [];
      mPCHFlags = [];
      mAsmFlags = [];
      mAddGCCIdentity = false;
      mCompilerVersion = null;
      mRcExt = ".res";
      mObjDir = "obj";
      mOutFlag = "-o";
      mExe = inExe;
      mAsmExe = inExe;
      mID = inID;
      mExt = ".o";
      mCached = false;
      mRcFlags = [];
   }

   public function getFlagStrings()
   {
      var result = new Array<String>();
      for(f in mFlags)
         result.push( f.toString() );
      return result;
   }

   public function addFlag(inFlag:String, inTag:String)
   {
      mFlags.push( new FlagInfo(inFlag, inTag) );
   }


   public function objToAbsolute()
   {
      if (mRelObjDir==null)
         mRelObjDir = mObjDir;
      mObjDir = Path.normalize( PathManager.combine( Sys.getCwd(), mRelObjDir ) );
   }

   public function getTargetPrefix()
   {
      var dir = mRelObjDir!=null ? mRelObjDir : mObjDir;
      dir = dir.split("\\").join("/");
      var parts = dir.split("/");
      // Trailing slash?
      var prefix = parts.pop();
      if (prefix=="")
         prefix = parts.pop();
      if (prefix==null)
         prefix = "";
      prefix = prefix.split("-").join("_");
      return prefix;
   }

   function addIdentity(ext:String,ioArgs:Array<String>)
   {
      var lang = switch ext {
         case "c": C;
         case "m": ObjC;
         case "mm": ObjCxx;
         case "cpp", "c++", "cc", "cxx": Cxx;
         default: null;
      }
      if (mAddGCCIdentity)
      {
         var identity = switch (lang)
           {
              case C : "c";
              case ObjC : "objective-c";
              case ObjCxx : "objective-c++";
              case Cxx : "c++";
              default:"";
         }
         if (identity!="")
         {
            ioArgs.push("-x");
            ioArgs.push(identity);
         }
      }
      return lang;
   }

   function addStandard(lang: Language, inFile: {
		var mCStandard:Null<Int>;
		var mCxxStandard:Null<Int>;
		var mObjCStandard:Null<Int>;
		var mObjCxxStandard:Null<Int>;
   }, args:Array<String>) {
		switch (lang) {
			case C:
				if (inFile.mCStandard != null) {
					if (BuildTool.isMsvc()) {
						if (inFile.mCStandard > 17) {
							args.push('/std:clatest');
						} else if (inFile.mCStandard >= 11) {
							args.push('/std:c${inFile.mCStandard}');
						}
					} else {
						args.push('-std=c${inFile.mCStandard}');
					}
				}
			case ObjC:
				if (inFile.mObjCStandard != null) {
					args.push('-std=c${inFile.mObjCStandard}');
				}
			case ObjCxx:
				if (inFile.mObjCxxStandard != null) {
					args.push('-std=c++${inFile.mObjCxxStandard}');
				}
			case Cxx:
				if (inFile.mCxxStandard != null) {
					if (BuildTool.isMsvc()) {
						if (inFile.mCxxStandard > 20) {
							args.push('/std:c++latest');
						} else if (inFile.mCxxStandard >= 14) {
							args.push('/std:c++${inFile.mCxxStandard}');
						}
					} else {
						args.push('-std=c++${inFile.mCxxStandard}');
					}
				}
		}
   }

   function addOptimTags(tagFilter:Array<String>)
   {
      var optimFlags = (tagFilter.indexOf("debug") >= 0 ? 1 : 0) +
                       (tagFilter.indexOf("release") >= 0 ? 1 : 0) +
                       (tagFilter.indexOf("optim-std") >= 0 ? 1 : 0) +
                       (tagFilter.indexOf("optim-none") >= 0 ? 1 : 0) +
                       (tagFilter.indexOf("optim-size") >= 0 ? 1 : 0);
      if (optimFlags==0)
         tagFilter.push("optim-std");
      else if (optimFlags>1)
         Log.error("More than one optimization tag has been set:" + tagFilter);
   }


   public function getCompilerDefines(inTags:String)
   {
      var args = new Array<String>();
      var tagFilter = inTags.split(",");
      addOptimTags(tagFilter);
      for(flag in mFlags)
         flag.add(args,tagFilter);
      return args;
   }

   public function getArgs(inFile:File)
   {
      if (inFile.isRust())
         return RustTool.getArgs(inFile);
      var nvcc = inFile.isNvcc();
      var asm = inFile.isAsm();
      var isRc = mRcExe!=null && inFile.isResource();
      var args = nvcc ? inFile.mGroup.mCompilerFlags.concat( BuildTool.getNvccFlags() ) :
                       inFile.mCompilerFlags.concat(inFile.mGroup.mCompilerFlags);
      var tagFilter = inFile.getTags().split(",");
      addOptimTags(tagFilter);
      if (!isRc && !asm)
         for(flag in mFlags)
            flag.add(args,tagFilter);
      var ext = mExt.toLowerCase();
      var ext = new Path(inFile.mName).ext;
      if (ext!=null)
         ext = ext.toLowerCase();
      else
         Log.error("Unkown extension for " + inFile.mName);


      var lang = addIdentity(ext,args);
      if (lang != null) {
         addStandard(lang, inFile, args);
      }
      var allowPch = false;

      if (asm)
         args = args.concat(mAsmFlags);
      else if (nvcc)
         args = args.concat(mNvccFlags);
      else if (isRc)
         args = args.concat(mRcFlags);
      else if (ext=="c")
         args = args.concat(mCFlags);
      else if (ext=="m")
         args = args.concat(mOBJCFlags);
      else if (ext=="mm")
         args = args.concat(mMMFlags);
      else if (ext=="cpp" || ext=="c++" || ext=="cc")
      {
         allowPch = true;
         args = args.concat(mCPPFlags);
      }

      if (isRc || inFile.getTags()!=inFile.mGroup.getTags())
         allowPch = false;

      if (inFile.mGroup.isPrecompiled() && allowPch)
      {
         var pchDir = getPchDir(inFile.mGroup);
         switch (mPCH) {
            case "msvc":
               args.push(mPCHUse + inFile.mGroup.mPrecompiledHeader + ".h");
               args.push(mPCHFilename + pchDir + "/" + inFile.mGroup.getPchName() + mPCHExt);
            case "gcc":
               args.unshift("-I"+pchDir);
            case "clang":
               if (usePchContentCheck(inFile.mGroup))
                  args.push(CLANG_PCH_CONTENT_CHECK);
               args.push("-include-pch");
               args.push(pchDir + "/" + inFile.mGroup.getPchName() + mPCHExt);
         }
      }

      return args;
   }

   public function createEmbedFile(srcName:String, destName:String, embedName:String, scramble:String)
   {
      try
      {
          var content = sys.io.File.getContent(srcName);
          var output = new Array<String>();

          if (scramble==null)
          {
             output.push( 'const char *$embedName = ' );
             content = content.split("\r").join("");
             content = content.split("\\").join( String.fromCharCode(1) );
             content = content.split('"').join('\\"');
             content = content.split(String.fromCharCode(1)).join("\\\\" );
             var lines = content.split("\n");
             for(line in lines)
                 output.push( '"$line\\n"' );
             output.push(";\n");
          }
          else
          {
             var bytes = haxe.io.Bytes.ofString(content);
             var byteLen = bytes.length;
             var key = haxe.io.Bytes.ofString(scramble);
             var keyLen = key.length;
             var state = 0;
             var line = "";

             output.push( 'int ${embedName}_len = $byteLen;' );
             output.push( 'static const unsigned char data[] = {' );
             for(i in 0...byteLen)
             {
                var ch = bytes.get(i);
                state = (((state + key.get(i%keyLen)) ^ ch) & 0xff);
                line += state + ",";
                if ( (i%10)==9 )
                {
                   output.push(line);
                   line = "";
                }
             }
             if (line!="")
                output.push(line);
             output.push( '};' );
             output.push( 'const unsigned char * $embedName = data;' );
          }
          sys.io.File.saveContent(destName, output.join("\n") );
      }
      catch(e:Dynamic)
      {
         Log.warn('Error creating $destName from $srcName: $e');
      }
   }

   public function cleanTmp(file:String)
   {
      if (BuildTool.keepTemp())
         return;

      try
      {
         if (file!=null && FileSystem.exists(file))
            FileSystem.deleteFile(file);
      }
      catch(e:Dynamic) { }
   }

   static public var printMutex = new Mutex();

   public function compile(inFile:File,inTid:Int,headerFunc:Void->Void,pchTimeStamp:Null<Float>,inProgress:Null<Progress>)
   {
      var obj_name = getObjName(inFile);
      var args = getArgs(inFile);
      var nvcc = inFile.isNvcc();
      var asm = inFile.isAsm();
      var rust = inFile.isRust();
      var exe = asm ? inFile.getAsmExe(mAsmExe) : nvcc ? BuildTool.getNvcc() : mExe;
      var nasm = asm && (exe.endsWith("nasm") || exe.endsWith("nasm.exe"));
      var isRc =  mRcExe!=null && inFile.isResource();
      if (isRc)
         exe = mRcExe;

      var found = false;
      var cacheName:String = null;
      if (mCompilerVersion!=null && inFile.mGroup.isCached())
      {
         cacheName = getHashedName(inFile, args);
         if (useCacheInPlace)
         {
            //Log.info(""," link cache for " + obj_name );
            obj_name = cacheName;
         }

         if (canReuse(inFile, cacheName, pchTimeStamp))
         {
            if (!useCacheInPlace)
               sys.io.File.copy(cacheName, obj_name);
            found = true;
            CompileCache.countReused();
            CompileCache.markUsed(cacheName);
         }
      }

      if (!found)
      {
         if (headerFunc!=null)
            headerFunc();

         var tmpFile:String = null;
         var delayedFilename:String = null;
         var finalName = obj_name;
         if (cacheName!=null && useCacheInPlace && !isRc)
            obj_name = cacheName + ".part" + (inTid < 0 ? 0 : inTid);

         if (rust) {}
         else if (inFile.mEmbedName!=null)
         {
            var srcDir =  Path.directory( inFile.mDir + "/" + inFile.mName);
            tmpFile = new Path( srcDir + "/" + inFile.mEmbedName + ".cpp").toString();
            Log.v("Creating temp file " + tmpFile);
            createEmbedFile( inFile.mDir + "/" + inFile.mName, tmpFile, inFile.mEmbedName, inFile.mScramble );
            args.push( tmpFile );
         }
         else
         {
            if (isRc)
               delayedFilename = (new Path( inFile.mDir + inFile.mName)).toString();
            else
               args.push( (new Path( inFile.mDir + inFile.mName)).toString() );
         }

         if (!rust)
         {
            var out = (nvcc||nasm) ? "-o " : mOutFlag;
            if (out.substr(-1)==" ")
            {
               args.push(out.substr(0,out.length-1));
               out = "";
            }

            args.push(out + obj_name);
         }

         if (delayedFilename!=null)
           args.push(delayedFilename);

         if (!Log.verbose && (inTid >= 0 && BuildTool.threadExitCode == 0))
         {
            printMutex.acquire();

            var tagInfo = inFile.mTags == null ? "" : "\x1b[3m" + inFile.mTags.split(",") + "\x1b[0m";
            var fileName = inFile.mName;
            var split = fileName.split("/");

            if (split.length > 1)
            {
               fileName = split.slice(0, split.length - 1).join("/") + "/";
               fileName = "\x1b[33m" + fileName + "\x1b[33;1m" + split[split.length - 1] + "\x1b[0m";
            }
            else
            {
               fileName = "\x1b[33;1m" + fileName + "\x1b[0m";
            }

            var output = "";

            if (inProgress != null)
            {
                inProgress.current++;

                output = ['-', inProgress.getFormattedProgress(), fileName, tagInfo].join(" ");
            }
            else
               output = ['-', fileName, tagInfo].join(" ");

            Log.info(output);

            printMutex.release();
         }

         if (!isRc && !asm && !nvcc && !rust)
         {
            var launcher = BuildTool.getCompilerLauncher();
            var exeName = Path.withoutDirectory(exe).toLowerCase();
            if (launcher!=null && exeName!="xcrun" && exeName!="xcrun.exe")
            {
               args.unshift(exe);
               exe = launcher;
            }
         }

         var compileStart = haxe.Timer.stamp();
         if (inTid >= 0)
         {
            if (inFile.mParts!=null && BuildTool.threadExitCode == 0)
            {
               if (ProcessManager.runStubborn(exe, args, null)!=0 && BuildTool.threadExitCode == 0)
               {
                  inFile.mClashed = true;
                  inFile.mClashText = ProcessManager.takeFailure();
                  Log.v(inFile.mClashText);
                  if (FileSystem.exists(obj_name))
                     FileSystem.deleteFile(obj_name);
                  return finalName;
               }
            }
            else if (BuildTool.threadExitCode == 0)
            {
               var err = rust ? RustTool.compile(inFile, args, obj_name) : ProcessManager.runCompileProcess(exe, args, null);
               cleanTmp(tmpFile);
               if (err!=0)
               {
                  if (FileSystem.exists(obj_name))
                     FileSystem.deleteFile(obj_name);
                  BuildTool.setThreadError(err);
               }
            }
         }
         else
         {
            var result = rust ? RustTool.compile(inFile, args, obj_name) : inFile.mParts!=null ? ProcessManager.runStubborn(exe, args, null) : ProcessManager.runCompileProcess(exe, args, null);
            cleanTmp(tmpFile);
            if (result!=0 && inFile.mParts!=null)
            {
               inFile.mClashed = true;
               inFile.mClashText = ProcessManager.takeFailure();
               Log.v(inFile.mClashText);
               if (FileSystem.exists(obj_name))
                  FileSystem.deleteFile(obj_name);
               return finalName;
            }
            if (result!=0)
            {
               if (FileSystem.exists(obj_name))
                  FileSystem.deleteFile(obj_name);
               Tools.exit (result);
               //throw "Error : " + result + " - build cancelled";
            }
         }
         CompileCache.recordTime(inFile.mName, haxe.Timer.stamp() - compileStart);

         if (obj_name != finalName)
         {
            var failed = inTid >= 0 && BuildTool.threadExitCode != 0;
            if (!failed && FileSystem.exists(obj_name))
            {
               try
               {
                  if (FileSystem.exists(finalName))
                     FileSystem.deleteFile(finalName);
                  FileSystem.rename(obj_name, finalName);
               }
               catch(e:Dynamic)
               {
                  sys.io.File.copy(obj_name, finalName);
                  FileSystem.deleteFile(obj_name);
               }
            }
            else if (FileSystem.exists(obj_name))
               FileSystem.deleteFile(obj_name);
            obj_name = finalName;
         }

         if (cacheName!=null)
         {
            CompileCache.countCompiled();
            CompileCache.markUsed(cacheName);
         }

         if (cacheName!=null && !useCacheInPlace)
         {
            Log.info("", " caching " + cacheName);
            sys.io.File.copy(obj_name, cacheName);
         }
      }

      return obj_name;
   }

   public function createCompilerVersion()
   {
      if ( mCompilerVersion==null)
      {
         var versionString = "";
         var command = "";

         if (mGetCompilerVersion==null)
         {
            command = mExe + " --version";
            versionString = ProcessManager.readStdout(mExe,["--version"]).join(" ");
         }
         else
         {
            command = mGetCompilerVersion;
            versionString = ProcessManager.readStderr(mGetCompilerVersion,[]).join(" ");
         }

         if (versionString=="" || versionString==null)
            Log.error("Could not deduce compiler version with " + command);

         Log.info("", "Compiler version: " +  versionString);

         mCompilerVersionString = versionString;
         mCompilerVersion = Md5.encode(versionString);
         mCached = true;
      }

      return mCached;
   }

   function getObjName(inFile:File)
   {
      var isRc = mRcExe!=null && inFile.isResource();

      var path = new Path(inFile.mName);
      var dirId = Md5.encode(BuildTool.targetKey + path.dir + inFile.mGroup.mId).substr(0,8) + "_";

      return PathManager.combine(mObjDir, inFile.mGroup.mObjPrefix + dirId + path.file + (isRc ? mRcExt : mExt) );
   }

   function getHashedName(inFile:File, args:Array<String>)
   {
      var sourceName = inFile.mDir + inFile.mName;
      if (!FileSystem.exists(sourceName))
         Log.error('Could not find source file "$sourceName"');
      var contents = sys.io.File.getContent(sourceName);
      var md5 = Md5.encode(contents + args.join(" ") +
          inFile.mGroup.mDependHash + mCompilerVersion + inFile.mDependHash +
          inFile.getUsedHash(inFile.mGroup.mUsedDepends) );
      return CompileCache.getCacheName(inFile.getCacheProject(),md5,mExt);
   }

   public function getCacheString(inFile:File)
   {
      var args = getArgs(inFile);
      return ("<contents>" + args.join(" ") + " " + inFile.mGroup.getDependString() +  " " + mCompilerVersionString + " " + inFile.getDependString() );
   }

   public function getCachedObjName(inFile:File)
   {
      if (mCompilerVersion!=null && useCacheInPlace && inFile.mGroup.isCached())
      {
         //trace(inFile.mName + " " + inFile.getTags().split(",") + " " + getFlagStrings() + " " + getArgs(inFile));
         return getHashedName(inFile, getArgs(inFile));
      }
      else
         return getObjName(inFile);
   }

   public function needsPchObj()
   {
      return mPCH == "msvc";
   }

   public function canReuse(inFile:File, inCacheName:String, inPchTimeStamp:Null<Float>):Bool
   {
      if (!FileSystem.exists(inCacheName))
         return false;
      var isRc = mRcExe!=null && inFile.isResource();
      if (!isRc && !CompileCache.checkObject(inCacheName, mExt))
         return false;
      if (inPchTimeStamp==null && !inFile.mGroup.mRespectTimestamp)
         return true;
      var time = FileSystem.stat(inCacheName).mtime.getTime();
      if (inPchTimeStamp!=null && time<inPchTimeStamp)
         return false;
      return !inFile.mGroup.mRespectTimestamp ||
         time>=FileSystem.stat(inFile.mDir + "/" + inFile.mName).mtime.getTime();
   }

   public function getPchTimeStamp(inGroup:FileGroup):Null<Float>
   {
      if (!needsPchObj() || !inGroup.isPrecompiled())
         return null;
      var base = getPchDir(inGroup) + "/" + inGroup.getPchName();
      if (!FileSystem.exists(base + mPCHExt) || !FileSystem.exists(base + mExt))
         return Math.POSITIVE_INFINITY;
      return FileSystem.stat(base + mExt).mtime.getTime();
   }

   function markPchUsed(inDir:String, inFile:String)
   {
      for(ext in [mPCHExt, mExt, ".cpp"])
         CompileCache.markUsed(PathManager.combine(inDir, inFile + ext));
   }

/*
   public function getPchObjName(group:FileGroup)
   {
      var pchDir = getPchDir(group);
      if (pchDir != "")
         return pchDir + "/" + group.getPchName() + mExt;
      throw "Missing precompiled directory name";
   }
*/
   public function getPchCompileFlags(inGroup:FileGroup)
   {
      var args = inGroup.mCompilerFlags.copy();
      var tags = inGroup.mTags.split(",");
      addOptimTags(tags);
      for(flag in mFlags)
         flag.add(args,tags);

      args = args.concat( mCPPFlags );
      // Allow clang to reuse a cached PCH when content matches, even if timestamp differs
      if (usePchContentCheck(inGroup))
         args.push(CLANG_PCH_CONTENT_CHECK);
      return args;
   }

   function usePchContentCheck(inGroup:FileGroup)
   {
      return mPCH=="clang" && inGroup.isCached() && clangSupportsPchContentCheck();
   }

   // -fpch-validate-input-files-content was added in clang 10, which Apple ships as Apple clang 12.
   // Without a recognisable version, leave it out.
   function clangSupportsPchContentCheck()
   {
      var version = ~/(Apple )?clang version ([0-9]+)\./;
      if (mCompilerVersionString==null || !version.match(mCompilerVersionString))
         return false;
      var major = Std.parseInt(version.matched(2));
      var isApple = StringTools.startsWith(version.matched(0), "Apple");
      return major!=null && major >= (isApple ? 12 : 10);
   }

   public function getPchDir(inGroup:FileGroup)
   {
      if (!inGroup.isCached())
         return inGroup.getPchDir(mObjDir);

      var args = getPchCompileFlags(inGroup);
      var md5 = Md5.encode(args.join(" ") + inGroup.mPrecompiledHeader +
                    inGroup.mDependHash + mCompilerVersion );
      return CompileCache.getPchDir(inGroup.getCacheProject(),md5);
   }

   function pchWorks(inGroup:FileGroup, inDir:String, inFile:String):Bool
   {
      var probe = PathManager.combine(inDir, inFile + "-probe");
      var args = getPchCompileFlags(inGroup).concat(mPCHFlags);
      addStandard(Cxx, inGroup, args);
      sys.io.File.saveContent(probe + ".cpp", "#include <" + inGroup.mPrecompiledHeader + ".h>\n");
      args.push(mPCHUse + inGroup.mPrecompiledHeader + ".h");
      args.push(probe + ".cpp");
      args.push(mPCHFilename + inDir + "/" + inFile + mPCHExt);
      args.push(mOutFlag + probe + mExt);
      var works = ProcessManager.runStubborn(mExe, args, null)==0;
      if (!works)
         Log.v("Precompiled header can not be used: " + ProcessManager.takeFailure());
      cleanTmp(probe + ".cpp");
      cleanTmp(probe + mExt);
      return works;
   }

   public function precompile(inGroup:FileGroup, inReuseIfPossible:Bool, inSomeCompiled:Bool)
   {
      // header will be like "hxcpp" or "wx/wx"
      var header = inGroup.mPrecompiledHeader;
      // file will be like "hxcpp" or "wx"
      var file = inGroup.getPchName();

      var args = getPchCompileFlags(inGroup);

      // Local output dir
      var dir = getPchDir(inGroup);

      // Like objs/hxcpp.pch or objs/wx.gch
      var pch_name = dir + "/" + file + mPCHExt;
      if (mPCH == "gcc")
         writePchForward(dir, file, header);
      if (inGroup.isCached() || inReuseIfPossible)
      {
          // No obj needed for gcc
          var obj = mPCH=="msvc" ? PathManager.combine(dir, file + mExt) : null;
          if (FileSystem.exists(pch_name) && (obj==null || FileSystem.exists(obj)) &&
              (obj==null || !inSomeCompiled || !inGroup.isCached() || pchWorks(inGroup, dir, file)) )
          {
             if (inGroup.isCached())
                markPchUsed(dir, file);
             return obj;
          }
      }

      args = args.concat( mPCHFlags );

		addStandard(Cxx, inGroup, args);

      //Log.info("", "Make pch dir " + dir );
      PathManager.mkdir(dir);

      if (mPCH == "msvc")
      {
         args.push( mPCHCreate + header + ".h" );
         var symbol = "link" + Md5.encode( PathManager.combine(dir, file + mExt) );
         args.push( "-Yl" + symbol  );

         // Create a temp file for including ...
         var tmp_cpp = dir + "/" + file + ".cpp";
         var outFile = sys.io.File.write(tmp_cpp,false);
         outFile.writeString("#include <" + header + ".h>\n");
         outFile.close();

         args.push( tmp_cpp );
         args.push(mPCHFilename + pch_name);
         args.push(mOutFlag + PathManager.combine(dir, file + mExt));
      }
      else
      {
         Log.info("", 'Creating PCH directory "$dir"');
         PathManager.mkdir(dir);
         args.push( "-o" );
         args.push(pch_name);
         args.push( inGroup.mPrecompiledHeaderDir + "/" + inGroup.mPrecompiledHeader + ".h" );
      }

      Log.info("Creating " + pch_name + "...", " - Precompile " + pch_name );
      var result = ProcessManager.runCommand("", mExe, args);
      if (result!=0)
      {
         var goes = 10;
         for(attempt in 0...goes)
         {
            try {
               if (FileSystem.exists(pch_name))
                  FileSystem.deleteFile(pch_name);
               break;
            }
            catch(error:Dynamic)
            {
               Log.warn('Error cleaning PCH file $pch_name: $error');
               if (attempt<goes-1)
                  Sys.sleep(0.25);
            }
         }
         Log.error("Could not create PCH");
         //throw "Error creating pch: " + result + " - build cancelled";
      }

      if (inGroup.isCached())
         markPchUsed(dir, file);

      if (mPCH == "msvc")
         return  PathManager.combine(dir, file + mExt);
      return null;
   }

   function writePchForward(dir:String, file:String, header:String)
   {
      var name = dir + "/" + file + ".h";
      if (FileSystem.exists(name))
         return;
      PathManager.mkdir(dir);
      sys.io.File.saveContent(name, "#pragma GCC system_header\n#include_next <" + header + ".h>\n");
   }

   public function setPCH(inPCH:String)
   {
      mPCH = inPCH;
      createCompilerVersion();
		if (inPCH != null && ~/clang/i.match(mCompilerVersionString)) {
         mPCH = "clang";
      }
      switch (mPCH) {
         case "gcc":
            mPCHExt = ".h.gch";
            mPCHUse = "";
            mPCHFilename = "";
         case "clang":
            mPCHExt = ".h.pch";
            mPCHUse = "";
            mPCHFilename = "";
         case "msvc":
            mPCHExt = ".pch";
            mPCHCreate = "-Yc";
            mPCHUse = "-Yu";
            mPCHFilename = "/Fp";
         default:
            mPCH = null;
      }
   }

   public function initPrecompile(inDefault:String)
   {
      if (mPCH==null)
         setPCH(inDefault);
      return mPCH!=null;
   }

}
