package hxcpp;

typedef FileTreeEntry =
{
   path:String,
   size:Float,
   time:Float,
   folder:Bool
}

#if cpp
@:cppFileCode('
#include <string>
#include <utility>
#include <vector>
#include <string.h>
#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#else
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#if !defined(HX_NX) && !defined(__SWITCH__) && !defined(EMSCRIPTEN)
#include <sys/statvfs.h>
#define HX_TREE_STATVFS
#endif
#if defined(__linux__)
#include <sys/sendfile.h>
#endif
#if defined(__APPLE__)
#include <copyfile.h>
#endif
#endif

struct HxTreeItem
{
   std::string path;
   double size;
   double time;
   bool folder;
};

static std::string hx_tree_join(const std::string &a, const std::string &b)
{
   if (a.empty()) return b;
   char last = a[a.size() - 1];
   return last == 47 || last == 92 ? a + b : a + "/" + b;
}

#if defined(_WIN32)
static std::wstring hx_tree_wide(const std::string &path)
{
   int count = MultiByteToWideChar(CP_UTF8, 0, path.c_str(), (int)path.size(), 0, 0);
   std::wstring result((size_t)(count > 0 ? count : 0), (wchar_t)0);
   if (count > 0) MultiByteToWideChar(CP_UTF8, 0, path.c_str(), (int)path.size(), &result[0], count);
   for (size_t i = 0; i < result.size(); i++)
      if (result[i] == 47) result[i] = 92;
   if (result.size() > 240 && result[1] == 58) result = std::wstring(L"\\\\\\\\?\\\\") + result;
   return result;
}

static std::string hx_tree_narrow(const wchar_t *text)
{
   int count = WideCharToMultiByte(CP_UTF8, 0, text, -1, 0, 0, 0, 0);
   if (count <= 1) return std::string();
   std::string result((size_t)count - 1, (char)0);
   WideCharToMultiByte(CP_UTF8, 0, text, -1, &result[0], count, 0, 0);
   return result;
}

static double hx_tree_seconds(const FILETIME &time)
{
   return (double)(((unsigned long long)time.dwHighDateTime << 32) | time.dwLowDateTime) / 10000000.0 - 11644473600.0;
}

static bool hx_tree_is_link(DWORD attributes, DWORD tag)
{
   return (attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 && (tag == 0xA000000C || tag == 0xA0000003);
}

static int hx_tree_kind(const std::string &path, double *size)
{
   WIN32_FILE_ATTRIBUTE_DATA data;
   std::wstring wide = hx_tree_wide(path);
   if (!GetFileAttributesExW(wide.c_str(), GetFileExInfoStandard, &data)) return 0;
   if (size) *size = (double)(((unsigned long long)data.nFileSizeHigh << 32) | data.nFileSizeLow);
   if (data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)
   {
      WIN32_FIND_DATAW found;
      HANDLE search = FindFirstFileW(wide.c_str(), &found);
      if (search != INVALID_HANDLE_VALUE)
      {
         FindClose(search);
         if (hx_tree_is_link(found.dwFileAttributes, found.dwReserved0)) return (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ? 4 : 3;
      }
   }
   return (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ? 2 : 1;
}

static bool hx_tree_list(const std::string &root, const std::string &prefix, std::vector<HxTreeItem> &into, bool details, bool folders, bool deep, int links = 0)
{
   WIN32_FIND_DATAW data;
   HANDLE search = FindFirstFileExW((hx_tree_wide(prefix.empty() ? root : hx_tree_join(root, prefix)) + L"\\\\*").c_str(), FindExInfoBasic, &data, FindExSearchNameMatch, 0, FIND_FIRST_EX_LARGE_FETCH);
   if (search == INVALID_HANDLE_VALUE) return false;
   do
   {
      if (wcscmp(data.cFileName, L".") == 0 || wcscmp(data.cFileName, L"..") == 0) continue;
      HxTreeItem item;
      std::string name = hx_tree_narrow(data.cFileName);
      item.path = prefix.empty() ? name : prefix + "/" + name;
      item.folder = (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
      item.size = item.folder ? 0 : (double)(((unsigned long long)data.nFileSizeHigh << 32) | data.nFileSizeLow);
      item.time = hx_tree_seconds(data.ftLastWriteTime);
      if (!item.folder || folders) into.push_back(item);
      int next = links + (hx_tree_is_link(data.dwFileAttributes, data.dwReserved0) ? 1 : 0);
      if (item.folder && deep && next <= 3) hx_tree_list(root, item.path, into, details, folders, deep, next);
   } while (FindNextFileW(search, &data));
   FindClose(search);
   return true;
}

static bool hx_tree_mkdir(const std::string &path)
{
   return CreateDirectoryW(hx_tree_wide(path).c_str(), 0) || GetLastError() == ERROR_ALREADY_EXISTS;
}

static bool hx_tree_copy_file(const std::string &from, const std::string &to)
{
   return CopyFileW(hx_tree_wide(from).c_str(), hx_tree_wide(to).c_str(), FALSE) != 0;
}

static bool hx_tree_rename(const std::string &from, const std::string &to)
{
   return MoveFileExW(hx_tree_wide(from).c_str(), hx_tree_wide(to).c_str(), MOVEFILE_REPLACE_EXISTING) != 0;
}

static bool hx_tree_unlink(const std::string &path)
{
   std::wstring wide = hx_tree_wide(path);
   if (DeleteFileW(wide.c_str())) return true;
   SetFileAttributesW(wide.c_str(), FILE_ATTRIBUTE_NORMAL);
   return DeleteFileW(wide.c_str()) != 0;
}

static bool hx_tree_rmdir(const std::string &path)
{
   return RemoveDirectoryW(hx_tree_wide(path).c_str()) != 0;
}

static double hx_tree_free(const std::string &path)
{
   ULARGE_INTEGER available;
   return GetDiskFreeSpaceExW(hx_tree_wide(path).c_str(), &available, 0, 0) ? (double)available.QuadPart : -1;
}
#else
static int hx_tree_kind(const std::string &path, double *size)
{
#if defined(__linux__)
   struct stat64 data;
   if (lstat64(path.c_str(), &data) != 0) return 0;
#else
   struct stat data;
   if (lstat(path.c_str(), &data) != 0) return 0;
#endif
   if (size) *size = (double)data.st_size;
   if (S_ISLNK(data.st_mode)) return 3;
   return S_ISDIR(data.st_mode) ? 2 : 1;
}

static bool hx_tree_list(const std::string &root, const std::string &prefix, std::vector<HxTreeItem> &into, bool details, bool folders, bool deep, int links = 0)
{
   DIR *folder = opendir((prefix.empty() ? (root.empty() ? std::string(".") : root) : hx_tree_join(root, prefix)).c_str());
   if (!folder) return false;
   std::vector<std::pair<std::string, int> > inside;
   while (struct dirent *entry = readdir(folder))
   {
      const char *name = entry->d_name;
      if (name[0] == 46 && (name[1] == 0 || (name[1] == 46 && name[2] == 0))) continue;
      HxTreeItem item;
      item.path = prefix.empty() ? std::string(name) : prefix + "/" + name;
      item.size = 0;
      item.time = 0;
      item.folder = false;
      bool linked = false;
      bool known = false;
#if defined(DT_DIR) && defined(DT_REG) && !defined(HX_NX)
      known = entry->d_type == DT_DIR || entry->d_type == DT_REG;
      item.folder = entry->d_type == DT_DIR;
#endif
      if (details || !known)
      {
         std::string full = hx_tree_join(root, item.path);
#if defined(__linux__)
         struct stat64 data;
         if (lstat64(full.c_str(), &data) != 0) continue;
         linked = S_ISLNK(data.st_mode);
         if (linked && stat64(full.c_str(), &data) != 0) continue;
#else
         struct stat data;
         if (lstat(full.c_str(), &data) != 0) continue;
         linked = S_ISLNK(data.st_mode);
         if (linked && stat(full.c_str(), &data) != 0) continue;
#endif
         item.folder = S_ISDIR(data.st_mode);
         item.size = item.folder ? 0 : (double)data.st_size;
         item.time = (double)data.st_mtime;
      }
      if (!item.folder || folders) into.push_back(item);
      if (item.folder && deep && links + (linked ? 1 : 0) <= 3) inside.push_back(std::make_pair(item.path, links + (linked ? 1 : 0)));
   }
   closedir(folder);
   for (size_t i = 0; i < inside.size(); i++)
      hx_tree_list(root, inside[i].first, into, details, folders, deep, inside[i].second);
   return true;
}

static bool hx_tree_mkdir(const std::string &path)
{
   return mkdir(path.c_str(), 0755) == 0 || errno == EEXIST;
}

static bool hx_tree_copy_file(const std::string &from, const std::string &to)
{
#if defined(__APPLE__)
   if (copyfile(from.c_str(), to.c_str(), 0, COPYFILE_CLONE) == 0) return true;
#endif
   int source = open(from.c_str(), O_RDONLY);
   if (source < 0) return false;
   struct stat info;
   int mode = fstat(source, &info) == 0 ? (int)(info.st_mode & 0777) : 0644;
   int target = open(to.c_str(), O_WRONLY | O_CREAT | O_TRUNC, mode | 0200);
   if (target < 0)
   {
      close(source);
      return false;
   }
   bool good = true;
   bool ended = false;
#if defined(__linux__)
   for (;;)
   {
      ssize_t sent = sendfile(target, source, 0, 1 << 24);
      if (sent > 0) continue;
      if (sent < 0 && errno == EINTR) continue;
      ended = sent == 0;
      break;
   }
#endif
   if (!ended)
   {
      std::vector<char> buffer(1 << 18);
      for (;;)
      {
         ssize_t got = read(source, &buffer[0], buffer.size());
         if (got < 0 && errno == EINTR) continue;
         if (got <= 0)
         {
            good = got == 0;
            break;
         }
         ssize_t done = 0;
         while (done < got)
         {
            ssize_t wrote = write(target, &buffer[0] + done, (size_t)(got - done));
            if (wrote < 0 && errno == EINTR) continue;
            if (wrote <= 0) break;
            done += wrote;
         }
         if (done < got)
         {
            good = false;
            break;
         }
      }
   }
   close(source);
   if (close(target) != 0) good = false;
   return good;
}

static bool hx_tree_rename(const std::string &from, const std::string &to)
{
   return rename(from.c_str(), to.c_str()) == 0;
}

static bool hx_tree_unlink(const std::string &path)
{
   return unlink(path.c_str()) == 0;
}

static bool hx_tree_rmdir(const std::string &path)
{
   return rmdir(path.c_str()) == 0;
}

static double hx_tree_free(const std::string &path)
{
#if defined(HX_TREE_STATVFS)
   struct statvfs data;
   if (statvfs(path.c_str(), &data) != 0) return -1;
   return (double)data.f_bavail * (double)(data.f_frsize ? data.f_frsize : data.f_bsize);
#else
   return -1;
#endif
}
#endif

static bool hx_tree_make(const std::string &path)
{
   if (path.empty()) return true;
   int kind = hx_tree_kind(path, 0);
   if (kind != 0) return kind == 2 || kind == 4 || (kind == 3 && hx_tree_mkdir(path));
   size_t slash = path.find_last_of("/\\\\");
   if (slash != std::string::npos && slash > 0 && !(slash == 2 && path[1] == 58) && !hx_tree_make(path.substr(0, slash))) return false;
   return hx_tree_mkdir(path);
}

static bool hx_tree_remove(const std::string &path)
{
   int kind = hx_tree_kind(path, 0);
   if (kind == 0) return true;
   if (kind == 4) return hx_tree_rmdir(path);
   if (kind != 2) return hx_tree_unlink(path);
   std::vector<HxTreeItem> items;
   hx_tree_list(path, std::string(), items, false, true, false);
   bool good = true;
   for (size_t i = 0; i < items.size(); i++)
      if (!hx_tree_remove(hx_tree_join(path, items[i].path))) good = false;
   return hx_tree_rmdir(path) && good;
}

static bool hx_tree_copy(const std::string &from, const std::string &to, bool replace)
{
   int kind = hx_tree_kind(from, 0);
   if (kind == 0) return false;
   if (kind != 2)
   {
      if (!replace && hx_tree_kind(to, 0) != 0) return true;
      size_t slash = to.find_last_of("/\\\\");
      if (slash != std::string::npos && !hx_tree_make(to.substr(0, slash))) return false;
      return hx_tree_copy_file(from, to);
   }
   std::vector<HxTreeItem> items;
   if (!hx_tree_list(from, std::string(), items, false, true, true) || !hx_tree_make(to)) return false;
   bool good = true;
   for (size_t i = 0; i < items.size(); i++)
   {
      std::string target = hx_tree_join(to, items[i].path);
      if (items[i].folder)
      {
         if (!hx_tree_make(target)) good = false;
      }
      else if (replace || hx_tree_kind(target, 0) == 0)
      {
         if (!hx_tree_copy_file(hx_tree_join(from, items[i].path), target)) good = false;
      }
   }
   return good;
}

static std::string hx_tree_text(::String path)
{
   const char *text = path.utf8_str();
   return text ? std::string(text) : std::string();
}
')
#end
@:keep
class FileTree
{
   public static function files(root:String):Array<String>
   {
      #if cpp
      final result:Array<String> = [];
      untyped __cpp__('{
         std::string path = hx_tree_text({0});
         std::vector<HxTreeItem> items;
         hx::EnterGCFreeZone();
         hx_tree_list(path, std::string(), items, false, false, true);
         hx::ExitGCFreeZone();
         {1}->reserve((int)items.size());
         for (size_t i = 0; i < items.size(); i++)
            {1}->push(::String::create(items[i].path.c_str(), (int)items[i].path.size()));
      }', root, result);
      return result;
      #elseif sys
      return [for (entry in entries(root)) if (!entry.folder) entry.path];
      #else
      return [];
      #end
   }

   public static function entries(root:String, deep:Bool = true):Array<FileTreeEntry>
   {
      final result:Array<FileTreeEntry> = [];
      #if cpp
      final paths:Array<String> = [];
      final numbers:Array<Float> = [];
      untyped __cpp__('{
         std::string path = hx_tree_text({0});
         std::vector<HxTreeItem> items;
         hx::EnterGCFreeZone();
         hx_tree_list(path, std::string(), items, true, true, {3});
         hx::ExitGCFreeZone();
         for (size_t i = 0; i < items.size(); i++)
         {
            {1}->push(::String::create(items[i].path.c_str(), (int)items[i].path.size()));
            {2}->push(items[i].folder ? -1.0 : items[i].size);
            {2}->push(items[i].time);
         }
      }', root, paths, numbers, deep);
      for (i in 0...paths.length)
      {
         final size:Float = numbers[i * 2];
         result.push({path: paths[i], size: size < 0 ? 0 : size, time: numbers[i * 2 + 1], folder: size < 0});
      }
      #elseif sys
      function walk(prefix:String):Void
      {
         final folder:String = prefix.length == 0 ? root : root + '/' + prefix;
         if (!sys.FileSystem.exists(folder)) return;
         for (name in sys.FileSystem.readDirectory(folder))
         {
            final path:String = prefix.length == 0 ? name : prefix + '/' + name;
            final info = sys.FileSystem.stat(root + '/' + path);
            final isFolder:Bool = sys.FileSystem.isDirectory(root + '/' + path);
            result.push({path: path, size: isFolder ? 0 : info.size, time: info.mtime.getTime() / 1000, folder: isFolder});
            if (isFolder && deep) walk(path);
         }
      }
      walk('');
      #end
      return result;
   }

   public static function size(root:String):Float
   {
      #if cpp
      var result:Float = 0;
      untyped __cpp__('{
         std::string path = hx_tree_text({0});
         std::vector<HxTreeItem> items;
         double total = 0;
         hx::EnterGCFreeZone();
         if (hx_tree_kind(path, &total) == 2)
         {
            total = 0;
            hx_tree_list(path, std::string(), items, true, false, true);
            for (size_t i = 0; i < items.size(); i++)
               total += items[i].size;
         }
         hx::ExitGCFreeZone();
         {1} = total;
      }', root, result);
      return result;
      #else
      var result:Float = 0;
      for (entry in entries(root))
         result += entry.size;
      return result;
      #end
   }

   public static function copy(from:String, to:String, replace:Bool = true):Bool
   {
      #if cpp
      var result:Bool = false;
      untyped __cpp__('{
         std::string source = hx_tree_text({0});
         std::string target = hx_tree_text({1});
         bool good = false;
         hx::EnterGCFreeZone();
         good = hx_tree_copy(source, target, {2});
         hx::ExitGCFreeZone();
         {3} = good;
      }', from, to, replace, result);
      return result;
      #else
      return false;
      #end
   }

   public static function move(from:String, to:String):Bool
   {
      #if cpp
      var result:Bool = false;
      untyped __cpp__('{
         std::string source = hx_tree_text({0});
         std::string target = hx_tree_text({1});
         bool good = false;
         hx::EnterGCFreeZone();
         size_t slash = target.find_last_of("/\\\\");
         if (slash != std::string::npos) hx_tree_make(target.substr(0, slash));
         good = hx_tree_rename(source, target);
         if (!good && hx_tree_kind(source, 0) != 0 && hx_tree_kind(target, 0) == 0)
         {
            good = hx_tree_copy(source, target, true);
            hx_tree_remove(good ? source : target);
         }
         hx::ExitGCFreeZone();
         {2} = good;
      }', from, to, result);
      return result;
      #else
      return false;
      #end
   }

   public static function remove(path:String):Bool
   {
      #if cpp
      var result:Bool = false;
      untyped __cpp__('{
         std::string target = hx_tree_text({0});
         bool good = false;
         hx::EnterGCFreeZone();
         good = !target.empty() && hx_tree_remove(target);
         hx::ExitGCFreeZone();
         {1} = good;
      }', path, result);
      return result;
      #else
      return false;
      #end
   }

   public static function make(path:String):Bool
   {
      #if cpp
      var result:Bool = false;
      untyped __cpp__('{
         std::string target = hx_tree_text({0});
         hx::EnterGCFreeZone();
         bool good = hx_tree_make(target);
         hx::ExitGCFreeZone();
         {1} = good;
      }', path, result);
      return result;
      #else
      return false;
      #end
   }

   public static function freeSpace(path:String):Float
   {
      #if cpp
      return untyped __cpp__('hx_tree_free(hx_tree_text({0}))', path);
      #else
      return -1;
      #end
   }
}
