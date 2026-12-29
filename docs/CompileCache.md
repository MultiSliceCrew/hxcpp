The Hxcpp Cache
---------------
The hxcpp compile cache is used to share object files between projects. This can alleviate the need to ship static libraries with external projects, since developers who use the library can compile the library just once, and then reuse it between projects.

The cache uses a hashing mechanism to tell if the contents of a file or its dependencies has changed, and combines this with the compiler version and flags to make specific object files for each change and each compiler congiguration.  This also allows some common haxe runtime and haxe generated files to share their object files between projects, even if in different directories.

Additional benefits include keeping some files outside the source tree, and being able to remove these temp files easily.

### Setup
A directory needs to be set aside to enable the cache.  If possible, this should be on fast storage, such as a SSD.  This is most easily done with an entry in the .hxcpp_config.xml file:
```xml
 <set name="HXCPP_COMPILE_CACHE" value="c:/hxcpp/cache" />
 <set name="HXCPP_CACHE_MB" value="4000" />
```
Keeping the path short can help in some border-line cases with some compilers where command-line length can become an issue.

The cache size defaults to 1 Gig.  For many cases, this is big enough.  However, on large projects, with several architectures and lots of debug information, this default can lead to "cache churn" where some files are evicted from the cache, even though they are likely to be used again.  Increasing the number of mega-bytes allocated to the cache can help here.

### Using The Cache
Groups without a `cache` entry use the cache too. The headers that each file includes are searched in the folders given with `-I`, and the content of every header found is part of the key of the object, so changing one recompiles only the files that use it. When the name of a header comes from a macro (`#include CONFIG_FILE`), all the headers of those folders count. `<cache value="false" />` leaves a group out, and `HXCPP_NO_AUTO_CACHE` turns this off for the whole build. Groups with a precompiled header still need the entry.

To use the cashe with your own libraries, the files group should have 'cache' entry to tell hxcpp that you have considered dependency issues when designing the group.

  ```xml
  <cache value="true" project="name" asLibrary="true" />
  ```

  - project = name of project used to manage and group object files in the cache
  - asLibrary = link the objs into a .lib file.

When linking a file group 'asLibrary', the object files are compiled and then the library tool is used to make a library from these object files.  This library is then added to the linker.  This has a few implications:
   - Object files that to not resolve any symbols directly are not added to the final executable
     + Can make final exe size smaller
     + If the object file only contains a handler that is self-registering via static constructor,
        then the constructor may not get called, leading to bugs.
   - Can help on some systems where the linker command-line length is an issue.


### Management
When compiling normally, hxcpp will check the cache size and evict the least used files to maintain the specified cache size.
Object files in the cache are grouped into "projects" to make management easier, and the hxcpp build tool can be used to explicitly manage the object files.
```
 haxelib run hxcpp cache [command] [project]
   Perform command on cache, either on specific project or all. commands:
    clear -- remove all files from cache
    days #days -- remove files older than "days"
    resize #megabytes -- Only keep #megabytes MB
    list -- list cache usage
    details -- list cache usage, per file
```
Start with
```
haxelib run hxcpp cache list
```
To get an idea of cache usage.



## Broken objects

Objects in the compile cache are checked before they are reused. An object that is empty, filled with zeros, cut short (an ELF file smaller than its section table), or not a known object format (ELF, Mach-O, COFF, LLVM bitcode or WebAssembly) is deleted and compiled again, with a warning.

This fixes links that fail with errors like `mold: fatal: ... unknown file type` or `file truncated` after a cache was saved from a build that was cancelled or crashed.

Objects are now compiled to a temporary `.part` file and renamed into the cache only after the compiler succeeds, so a cancelled build no longer leaves half-written objects in the cache.

Before linking, the build prints how many objects came from the cache, how many were compiled and how many broken objects were rebuilt.

Define `HXCPP_NO_CACHE_VERIFY` (or set it in the environment) to skip the checks.


## Build order and timing

Files that need compiling are started largest first, so the biggest files do not end up running alone at the end of a parallel build. Define `HXCPP_KEEP_COMPILE_ORDER` to keep the order from the build files.

Set `HXCPP_SLOWEST` (as a define or in the environment) to print the total compile time and the slowest files before linking. `HXCPP_SLOWEST=20` lists twenty files, any other value lists ten.

On macOS the number of compile threads now comes from `sysctl hw.logicalcpu`, which answers right away, instead of `system_profiler`, which could take several seconds on every build step.


## Out of memory retries

When the compiler is killed because the machine ran out of memory (for example `Killed signal terminated program cc1plus`, `clang frontend command failed due to signal`, `out of memory`, or MSVC `C1060`), the file is compiled again by itself while the other threads keep going. Other errors are reported right away as before.

Set `HXCPP_COMPILE_RETRIES` to change how many times a file is retried. The default is 1, and 0 turns retries off.

## Memory aware threads

Set `HXCPP_MEM_PER_JOB_MB` to the memory one compile needs, and the thread count is lowered so the jobs fit in the free memory. Free memory comes from `/proc/meminfo` on Linux and from 70% of `hw.memsize` on macOS. It is ignored when `HXCPP_COMPILE_THREADS` is set.

## Build report

Set `HXCPP_BUILD_REPORT` to a file path to write a JSON report before each link, with the target, thread count, cache stats, total compile time and every file's compile time, slowest first. Each link adds an entry to the array in the file, so one build of several targets keeps them all.
