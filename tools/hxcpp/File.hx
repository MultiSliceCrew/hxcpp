import sys.FileSystem;
using StringTools;

#if haxe4
import sys.thread.Mutex;
#elseif cpp
import cpp.vm.Mutex;
#else
import neko.vm.Mutex;
#end

class File
{
   static var mFileHashes = new Map<String,String>();
   static var mUsedNames = new Array<String>();
   static var mUsedPaths = new Map<String,String>();
   static var mFileUses = new Map<String,Array<String>>();
   public var mName:String;
   public var mDir:String;
   public var mDependHash:String;
   public var mDepends:Array<String>;
   public var mCompilerFlags:Array<String>;
   public var mGroup:FileGroup;
   public var mTags:String;
   public var mFilterOut:String;
   public var mEmbedName:String;
   public var mScramble:String;
   public var mCStandard:Null<Int>;
   public var mCxxStandard:Null<Int>;
   public var mObjCStandard:Null<Int>;
   public var mObjCxxStandard:Null<Int>;
   public var mParts:Array<File>;
   public var mClashed:Bool;
   public var mClashText:String;
   public var mIncludeHash:String;
   var mSize:Null<Float>;
   static public var mDependMutex = new Mutex();

   public function new(inName:String, inGroup:FileGroup)
   {
      mName = inName;
      mDir = "";
      if (inGroup.mDir != "" && !PathManager.isAbsolute(mName))
         mDir = inGroup.mDir;
      if (mDir!="") mDir += "/";
      // Do not take copy - use reference so it can be updated
      mGroup = inGroup;
      mDepends = [];
      mCompilerFlags = [];
      mEmbedName = null;
      mScramble = null;
      mTags = null;
   }
   
   public function getSize():Float
   {
      if (mParts!=null)
      {
         var total = 0.0;
         for(part in mParts)
            total += part.getSize();
         return total;
      }
      if (mSize==null)
      {
         try
         {
            mSize = FileSystem.stat(mDir + mName).size;
         }
         catch(e:Dynamic)
         {
            return 0;
         }
      }
      return mSize;
   }

   inline public function getCacheProject() return mGroup.getCacheProject();

   public function isNvcc() return mGroup.mNvcc;

   public function isAsm() return mName.endsWith(".asm");

   public function getAsmExe(compilerAsm:String) return mGroup.getAsmExe(compilerAsm);

   public function isResource() return mName.endsWith(".rc");

   public function isRust() return RustTool.isRust(mName);

   public function keep(inDefines:Map<String,String>)
   {
      return mFilterOut==null || !inDefines.exists(mFilterOut);
   }

   public function getTags()
   {
      return mTags==null ? mGroup.mTags : mTags;
   }

   public function setTags(inTags:String)
   {
      return mTags=inTags;
   }

   public function computeDependHash(localCache:Map<String,String>)
   {
      mDependHash = "";
      for(depend in mDepends)
         mDependHash += getFileHash(depend,localCache);
      if (mIncludeHash!=null)
         mDependHash += mIncludeHash;
      mDependHash = haxe.crypto.Md5.encode(mDependHash);
   }

   public function scanIncludes(inArgs:Array<String>)
   {
      if (!isRust() && FileSystem.exists(mDir + mName))
         mIncludeHash = IncludeScanner.forArgs(inArgs).hash(mDir + mName);
   }

   public static function trackUsed(inPath:String)
   {
      var name = haxe.io.Path.withoutDirectory(inPath);
      if (!mUsedPaths.exists(name))
      {
         mUsedNames.push(name);
         mUsedPaths.set(name, inPath);
      }
   }

   static function rememberUses(inName:String, inContent:String)
   {
      if (mUsedNames.length==0 || inContent.indexOf(".h>")<0 && inContent.indexOf('.h"')<0)
         return;
      var uses:Array<String> = null;
      for(name in mUsedNames)
         if (inContent.indexOf(name)>=0)
         {
            if (uses==null)
               uses = [];
            uses.push(name);
         }
      if (uses!=null)
         mFileUses.set(inName, uses);
   }

   public function getUsedHash(inTracked:Array<String>):String
   {
      if (inTracked.length==0)
         return "";
      mDependMutex.acquire();
      var result = "";
      try
      {
         var found = new Map<String,Bool>();
         var pending = new Array<String>();
         function add(path:String)
         {
            getFileHash(path, null);
            var uses = mFileUses.get(path);
            if (uses!=null)
               for(name in uses)
                  if (!found.exists(name))
                  {
                     found.set(name, true);
                     pending.push(name);
                  }
         }
         if (mParts!=null)
         {
            for(part in mParts)
               add(part.mDir + part.mName);
         }
         else
            add(mDir + mName);
         for(depend in mDepends)
            add(depend);
         while(pending.length>0)
            add(mUsedPaths.get(pending.pop()));
         for(path in inTracked)
            if (found.exists(haxe.io.Path.withoutDirectory(path)))
               result += getFileHash(path, null);
      }
      catch(e:Dynamic)
      {
         mDependMutex.release();
         throw e;
      }
      mDependMutex.release();
      return result;
   }

   public function getDependString()
   {
      return "FILES(" + mDepends.join(",") + ")";
   }

   public static function getFileHash(inName:String,localCache:Map<String,String>)
   {
      if (localCache==null)
      {
         var result = mFileHashes.get(inName);
         if (result==null)
         {
            var content = sys.io.File.getContent(inName);
            result = haxe.crypto.Md5.encode(content);
            mFileHashes.set(inName,result);
            rememberUses(inName,content);
         }
         return result;
      }
      else
      {
         var result = localCache.get(inName);
         if (result!=null)
            return result;

         mDependMutex.acquire();
         result = mFileHashes.get(inName);
         mDependMutex.release();

         if (result==null)
         {
            var content = sys.io.File.getContent(inName);
            result = haxe.crypto.Md5.encode(content);
            mDependMutex.acquire();
            mFileHashes.set(inName,result);
            rememberUses(inName,content);
            mDependMutex.release();
         }

         localCache.set(inName,result);
         return result;
     }
   }

   public function isOutOfDate(inObj:String, ?dependDebug:String->Void)
   {
      if (!FileSystem.exists(inObj))
      {
         return true;
      }

      var obj_stamp = FileSystem.stat(inObj).mtime.getTime();
      if (mGroup.isOutOfDate(obj_stamp))
      {
         if (dependDebug!=null)
            dependDebug(mName + "  - whole group is out of date " + mGroup.getNewestFile() + " " + obj_stamp + " < " + mGroup.mNewest);
         return true;
      }

      var source_name = mDir+mName;
      if (!FileSystem.exists(source_name))
      {
         Log.error("Could not find source file \"" + source_name + "\"");
         //throw "Could not find source '" + source_name + "'";
      }
      var source_stamp = FileSystem.stat(source_name).mtime.getTime();
      if (obj_stamp < source_stamp)
      {
         if (dependDebug!=null)
            dependDebug(mName + ' - stamped $obj_stamp < $source_stamp');
         return true;
      }
      for(depend in mDepends)
      {
         if (!FileSystem.exists(depend))
         {
            Log.error("Could not find dependency \"" + depend + "\" for \"" + mName + "\"");
            //throw "Could not find dependency '" + depend + "' for '" + mName + "'";
         }
         var dependTime =  FileSystem.stat(depend).mtime.getTime();
         if (dependTime > obj_stamp )
         {
            if (dependDebug!=null)
               dependDebug(mName + ' - depend $obj_stamp < $dependTime');
            return true;
         }
      }
      return false;
   }
}
