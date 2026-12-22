import haxe.io.Path;
import sys.FileSystem;
import sys.io.Process;

using StringTools;

class AppleTools
{
   static var resolved = new Map<String,String>();
   static final KEEP = ["SDKROOT", "CPATH", "LIBRARY_PATH"];

   public static function resolve(command:String):String
   {
      if (command == null || !command.startsWith("xcrun --sdk "))
         return command;
      if (resolved.exists(command))
         return resolved.get(command);
      var found = find(command);
      resolved.set(command, found);
      return found;
   }

   static function find(command:String):String
   {
      var parts = command.split(" ").filter(part -> part != "");
      if (parts.length != 4)
         return command;

      var sdk = parts[2];
      var path = readLine(["--sdk", sdk, "--find", parts[3]]);
      if (path == null || !path.startsWith("/") || path.indexOf(" ") >= 0 || !FileSystem.exists(path))
         return command;

      var environment = readLines(["--sdk", sdk, "env"]);
      var values = new Map<String,String>();
      for (line in environment)
      {
         var split = line.indexOf("=");
         if (split > 0)
            values.set(line.substr(0, split), line.substr(split + 1));
      }
      if (!values.exists("SDKROOT"))
         return command;

      for (name in KEEP)
         if (values.exists(name) && Sys.getEnv(name) == null)
            Sys.putEnv(name, values.get(name));

      Log.v('Using $path in place of "$command"');
      return path;
   }

   static function readLine(args:Array<String>):Null<String>
   {
      var lines = readLines(args);
      return lines.length > 0 ? lines[0].trim() : null;
   }

   static function readLines(args:Array<String>):Array<String>
   {
      try
      {
         var process = new Process("xcrun", args);
         var output = process.stdout.readAll().toString();
         var code = process.exitCode();
         process.close();
         return code == 0 ? output.split("\n") : [];
      }
      catch (e:Dynamic)
      {
         return [];
      }
   }

   public static function writeSymbols(output:String):Null<String>
   {
      var symbols = output + ".dSYM";
      if (ProcessManager.runCommand("", "xcrun", ["dsymutil", output, "-o", symbols], true, true, true) != 0)
      {
         Log.warn("Could not write " + symbols);
         return null;
      }
      return symbols;
   }

   public static function prepareLinkCache(flags:Array<String>):Void
   {
      var prefix = "-Wl,-cache_path_lto,";
      for (flag in flags)
         if (flag.startsWith(prefix))
         {
            var folder = flag.substr(prefix.length);
            if (folder != "" && !FileSystem.exists(folder))
               PathManager.mkdir(folder);
         }
   }
}
