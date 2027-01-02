BrenninhoTools fork
------------------------------------------------------------

* Files: hxcpp.FileTree works with whole folders in native code. `files` and `entries` list a folder and everything inside of it in one call, without asking the system about each file when the folder already says what it is: 2391 files went from 5.2 to 2.4 ms on Linux, and the difference is bigger on Windows and on the storage of Android, where each question is slow. `copy`, `move` (also to another disk), `remove`, `make`, `size` and `freeSpace` do the rest, with long paths on Windows, and links are removed without touching what they point to
* XML: Xml.parse is about 1.9x faster for normal files. It reads the text once, looks for the end of each value instead of changing state for every letter, and reuses the names of the nodes and attributes that repeat. A file with something unusual goes through the original parser, so the results and the error messages are the same (compared with 200 thousand random texts)
* Arrays: finding an object with indexOf, lastIndexOf, contains or remove is about 6x faster (1000 objects went from 6.0 to 0.93 microseconds). Lists of objects compared every item as if it could be a number or a text, with several virtual calls each. The results are the same, also in lists that mix objects with other values
* Arrays: sort finds what is in order already and only places the rest. A sorted list of 1000 objects went from 47 to 6.4 microseconds and one with a new item at the end from 51 to 12, which is what groups that sort every frame do. Equal items keep their order as before
* Arrays: haxe.ds.ArraySort uses the native sort, about 4x faster with the same result
* Build: Rust files. `<setup name="rust" />` looks for rustc and defines HXCPP_RUST when it can make code for the platform of the build, and `<file name="rust/lib.rs" if="HXCPP_RUST" />` compiles that crate, with every file it is made of, into one object that joins the ones of C++. It works for Windows, macOS, iOS, Linux and Android, uses the compile cache, and installs the target with rustup when it is missing. See docs/build_xml/Files.md
* Math.random and Std.random: about 11x faster (44 to 4 nanoseconds), with 53 bits instead of 32, and each thread has its own numbers without waiting for the others. On Windows every new thread gave the same numbers, in the same order, in every run
* Strings: joining a text and an integer is about 30% faster, integers no longer go through printf
* Sockets: setTimeout also limits how long a connection can take, on every system. A server that did not answer held the thread for one to two minutes on Windows, macOS and iOS, and on Linux and Android the time ran out in silence and the first write waited for it again. Socket.connect now throws "Timeout"
* Sockets: on Windows a read that ran out of time throws Blocked like on the other systems, instead of looking like the end of the connection. Accepted connections no longer raise SIGPIPE on macOS and iOS, and a send that a signal interrupts continues
* SSL: writing to a secure connection that the other side closed ended the whole program with SIGPIPE on Linux and Android. It throws an error now. The errors of setHostname and of the configuration say what went wrong, they always said error 1
* Numbers: -0.0 stays negative when it goes through a Dynamic
* Tracy: merged the tracy-stuff branch of FunkinCrew/hxcpp, with parameters that can be changed from the profiler (__hxcpp_tracy_parameter_setup and _get) and frame images (__hxcpp_tracy_frame_image)
* Build: with HXCPP_EXIT_ON_ERROR, which Lime always uses, a compile error left the build waiting forever on Linux and macOS. It ends as soon as the files that are compiling finish
* GC: an object in use could be freed when the compiler kept only the address of one of its members, which clang does at -O2 in loops that read a map or an array. The memory was then used for something else, and the game crashed later in a place that had nothing to do with it. Pointers to any part of an object now keep it alive, and in its place
* GC: on 64 bit Android the registers are saved by hxcpp and not by setjmp, which scrambles them, so objects that were only in a register are found. On Linux, Android, macOS and iOS the registers of a thread that waits, for a mutex or a file, are also taken from the functions that already returned
* Threads: a function finds the context of its thread with one instruction on Linux, and without calling a system function on the main thread of 64 bit Android. Almost every function looks for it, so code that makes many short calls runs faster: a script interpreter went from 112 to 102 ms. HXCPP_NO_FAST_TLS goes back to pthread_getspecific
* Maps: maps with objects as keys remember the numbers of the last objects of each thread until the next collection, instead of taking a lock and searching the list of every object that ever was a key
* Build: with HXCPP_COMPILE_CACHE every group of files uses the compile cache, not only the ones with a `<cache>` in their build file. Native libraries (quickjs, luau, miniaudio, SDL, harfbuzz and so on) were compiled again in every clean build. The headers that each file includes are followed and their content is part of its key, so changing a header recompiles only the files that use it. `<cache value="false" />` leaves a group out and HXCPP_NO_AUTO_CACHE turns it off for the whole build
* Build: HXCPP_JUMBO joins files of the same package instead of files picked by their name. Changing or updating one library recompiles its own chunks and the ones that use it, 3 to 5 times less code than before in a big game where the changes used to be spread over most chunks, and a clean build reads about 40% less headers. Chunks have the name of their package, and HXCPP_JUMBO_KB sets how much source goes in each one (800 KB by default)
* Build: "Compiling group" counts only the files that need the compiler, and a group that is complete in the cache does not create its precompiled header
* Windows: objects from a restored cache are reused when its precompiled header (.pch) is there too. Before using a restored one, a tiny file is compiled with it, and if the compiler refuses it the header and the objects that depend on it are made again
* Windows: fixed "cannot convert argument 3 to const size_t" in String.cpp
* SSL: mbedtls 3.6.8, which adds TLS 1.3 and fixes SHA-384 and SHA-512 signatures and certificate chains sent out of order, from FunkinCrew/hxcpp. Nintendo Switch support was brought to the new version
* Build: a compiler that the system stops for lack of memory runs again on its own, up to twice, also when it was compiling joined files. Clang does its work inside the process that gets stopped, and that ended the compile thread without an error: the build went on without the file and failed much later, in the link step, with "no such file or directory"
* GC: on phones and computers with strong and weak cores, the threads that help the collector stay on the strong ones, because the main thread waits for them. Android uses up to 4 of them when there are enough strong cores, it was always 2, and a computer with 2 cores no longer starts 4
* Cpu: added setRole(Main, FrameHelper, Worker or Background), which gives the current thread the priority, cores and power saving for what it does on each system, clusters() and strengths() to know which cores are stronger, and speedLimit(), which goes down when a hot device slows its processor
* Zip: haxe.zip.Compress and Uncompress count the bytes of each execute call again, not the ones since the stream opened. Unpacking anything bigger than the buffer (64 KB in Uncompress.run) failed with OutsideBounds
* Strings: indexOf and split look for text many bytes at a time (memchr) instead of comparing at every position. Not finding a word in 50 KB went from 83 to 0.7 microseconds, splitting 3000 lines from 215 to 83, and StringTools.replace on 50 KB from 284 to 122
* EReg: an expression that runs often becomes machine code (PCRE2 JIT) on Windows, Linux and Android. A short match went from 1144 to 54 nanoseconds. It starts after 24 matches or 16 KB of text, so expressions used a few times cost the same as before. HXCPP_NO_PCRE_JIT turns it off, and HXCPP_PCRE_JIT turns it on for macOS, where a signed app needs the entitlement for it. iOS does not allow it
* Numbers: floats and integers become text without printf, about 4x faster for floats, with exactly the same characters. Very big, very small and special numbers, and other float formats, still use printf
* Threads: Mutex.acquire and Deque only tell the collector that the thread may wait when the lock is taken by another thread. A free mutex went from 95 to 18 nanoseconds and a push and pop from 157 to 53
* Threads: on Linux, Android, macOS and iOS a wait with a time limit no longer keeps a core busy when its end falls exactly on a whole second
* Build: joined files (HXCPP_JUMBO) are compiled with the same C++ standard as the files they join. Without it clang refused the precompiled header ("C++14 was disabled in PCH file but is currently enabled"), so on Android and macOS every joined file failed after minutes of work and all the files were compiled one by one. GCC gave no error, but compiled every joined file without the precompiled header
* Build: when files can not share a chunk, only the ones named in the errors are compiled alone. The others are joined again, up to three times, and the log says which names clashed
* Build: HXCPP_LINUX_CLANG compiles with clang on Linux, about 30% faster than GCC at the same optimization level, and a CXX with "clang" in its name is treated as clang
* Build: FastFloat.h, FastHash.h, FastJson.h, Memory.h and DynamicImpl.h are followed file by file. Changing one of them recompiles only the files that include it instead of the whole project, and the compile cache keeps the rest. In a build file, `<depend name="..." onlyIfUsed="true" />` does the same for other headers
* Linux: big blocks of memory made by native code go back to the system when they are freed. glibc raised the size that it gives back every time a bigger block was freed, up to 32 MB, so games that load and free pictures kept growing. The variables MALLOC_MMAP_THRESHOLD_ and MALLOC_TRIM_THRESHOLD_ still choose other sizes, and HXCPP_KEEP_MALLOC_DEFAULTS keeps the old behaviour
* JSON: fixed a crash or lost field names when a file with many different field names was read while another thread made the collector run. The list of names was filled without telling the generational collector, so the names could be freed while the file was still being read
* GC: a thread that attaches at the moment a collection ends can no longer start without its list of changed objects, which lost what it wrote to old objects. Threads that attach often, such as video callbacks, were the most exposed
* Threads: closing the application while a native thread attaches, such as a video still playing, no longer crashes on exit
* Build: the compile cache notices changes in every header of hxcpp. 23 of them, FastJson.h, FastHash.h, Memory.h and FieldRef.h included, were missing from the list, so old objects were reused after updating
* Build: HXCPP_JUMBO=auto picks the number of chunks from the amount of files. When two files can not share a chunk, the files of that chunk are compiled on their own instead of failing the build, and they are remembered in jumbo-apart.txt for the next builds. Real errors still stop the build and point to the file. Files over HXCPP_JUMBO_MAX_KB (256) stay on their own, chunks use the precompiled header, and the chunks with more code start first
* ARM: Type.getInstanceFields no longer crashes with SIGBUS on ARM processors, where the cached list was swapped with a pointer sized atomic operation inside a class object that the GC only aligns to 4 bytes. Android apps closed right after opening because of it. The list is now published with an int flag, which is always aligned
* Android: libraries are linked with packed relocations when the minimum version is Android 9 (API 28) or newer (`--pack-dyn-relocs=android+relr`), and Android 6 to 8 get the older packing. A big app has millions of them: 54 MB of them became about half a MB in one game, which is that much less to download, keep and read at every start. HXCPP_ANDROID_NO_PACKED_RELOCATIONS turns it off. Toolchains can test the API level with ANDROID_API28+ and the like
* JSON: haxe.Json.parse and haxe.Json.stringify run in native code (hx/FastJson.h), about 3 to 4x faster, and the parsed data uses about half the memory because each object is made with the exact number of fields and typed arrays are created right away. Texts with errors or unusual content go through the Haxe parser, so results, field order and error messages are the same
* Hashing: haxe.crypto.Md5, Sha1, Sha256, Crc32 and Base64 run in native code with the same results. On 1 MB, Crc32 is about 20x faster, Md5, Sha256 and Base64 about 4 to 6x. hxcpp.Hash.crc32 reads 8 bytes at a time
* Reflection: Type.getInstanceFields keeps the list of each class instead of searching for repeated names on every call, which took time with the square of the number of fields. A class with 360 fields went from 218 to 2 microseconds
* Objects: anonymous objects find fields whose names have the same hash, no longer read past the end with exactly 5 fields or when a field is removed, and list the fields in the order they were written
* Build: HXCPP_JUMBO works with cppia hosts (-D scriptable). The script functions that every class declares with the same names clashed when files were joined, so each file in a chunk now gets its own names
* SSL: on iOS and tvOS a site is only accepted when the system trusts its whole certificate chain and the certificate is for that site. Before, a certificate for another site or a chain signed by an unknown authority was accepted. The intermediates the site sends are given to the system too
* SSL: macOS asks the system when the bundled roots do not know a certificate, so certificates trusted in the Keychain work, and it still connects when the root keychain can not be opened. A custom CA store stays strict on every Apple platform
* CPU: Cpu.setQos and Cpu.qos pick a thread priority on every platform, using quality of service classes on macOS and iOS, where setNice now works too. Cpu.performanceCoreCount and efficiencyCoreCount read the core types of Apple chips, Cpu.currentCore works there, and Cpu.setRealtime gives a thread a fixed share of each period for audio
* Tasks: TaskPool takes a thread priority, and its workers run as user initiated work on macOS and iOS so they get the fast cores
* GC: on macOS and iOS the collector threads run with the priority of the main thread that waits for them, and there is one per fast core, from 2 to 4, where iOS always had 2. HXCPP_GC_THREADS picks the count, up to 8
* Memory: Memory.pressure follows the memory pressure of macOS and iOS instead of only the free memory, Memory.processLimit is how much iOS lets the app use, and canAfford and the pressure levels count from that limit. Memory.compressed is the part of the process the system compressed
* Crash reports: on macOS and iOS the native stack starts at the instruction that crashed, also in a stack overflow, and the report has the system and device, the registers, the UUID and load address of each binary for atos, and the name and reason of an uncaught Objective-C exception
* Files: FileWatcher gets changes from the system on macOS (FSEvents)
* macOS and iOS: the compiler is found once instead of running xcrun for every file, and compiler launchers such as ccache work there. HXCPP_KEEP_XCRUN goes back to xcrun
* macOS and iOS: release builds link with -dead_strip (HXCPP_APPLE_NO_DEAD_STRIP turns it off), the ThinLTO cache uses HXCPP_COMPILE_CACHE, HXCPP_DSYM keeps line tables and writes a dSYM next to macOS binaries, HXCPP_APPLE_CPU sets -mcpu on ARM64, ARM64 Macs target macOS 11, and the simulator has the same optimization options as the device
* Floats: hxcpp.FastFloat copies, fills, scales, adds, clamps and measures 32-bit float buffers, transforms points and builds textured quads with NEON on ARM64 and SSE2 on x86, in the shared header hx/FastFloat.h
* Memory: hxcpp.Memory.trim gives memory freed by native code back to the system (malloc_trim, M_PURGE, malloc_zone_pressure_relief or HeapCompact), and GcControl.loading calls it after collecting
* Build: with HXCPP_JUMBO, files edited in the last builds leave their jumbo chunk and compile on their own, so editing the same class again rebuilds only that class instead of its whole chunk. They go back after HXCPP_JUMBO_HOT_BUILDS builds without changes (10 by default), at most a twentieth of the files are kept out, and HXCPP_JUMBO_HOT=0 turns it off
* Build: compile times are kept in compile-times.txt in the obj folder and the next build starts the files that took longest, using the measured time instead of the file size, which shortens the wait for the last files on every core
* Hashing: hxcpp.Hash with native xxHash64, xxHash32, CRC32 (continuable) and FNV-1a 64 over Bytes or a range of them, hex helpers and a file checksum, in the shared header hx/FastHash.h
* Files: hxcpp.MappedFile maps a file read-only (mmap on Linux, Android, macOS and iOS, file mapping on Windows) so parts of big files can be read, copied into Bytes or hashed without loading them whole, with read-ahead and drop hints
* Files: hxcpp.FileWatcher reports added, changed and removed files in a folder and its subfolders without blocking, from inotify on Linux and Android and by comparing the folder on a timer elsewhere
* Crash reports: hxcpp.CrashReport.install writes a report on SIGSEGV, SIGABRT, SIGBUS, SIGFPE, SIGILL and SIGTRAP (Linux, macOS, Android, iOS) or an unhandled exception (Windows) with the native stack as module and offset, the Haxe stack when HXCPP_STACK_TRACE is on, and values from CrashReport.set, then passes the crash on to the system. Critical errors and writeException cover Haxe errors, and pending and clear read the reports on the next start
* GC: hxcpp.GcControl holds automatic collections during gameplay with a growth limit, collects early in calm frames with idle, does a full collection and compaction for loading screens, keeps a soft heap limit and can collect on critical memory pressure
* Tasks: TaskFuture.then chains work on the pool, TaskPool.after runs a task once its dependencies are done, TaskPool.reduce maps and joins ranges, hxcpp.TaskGroup follows a set of tasks with progress, a done listener and cancel, and hxcpp.FrameQueue runs main thread jobs within a time budget per frame
* Build: HXCPP_JUMBO compiles the generated Haxe sources in combined chunks (HXCPP_JUMBO=N picks the chunk count), so headers are parsed once per chunk for faster clean builds. Files are bucketed by name so adding a class only rebuilds its chunk, and HXCPP_NO_JUMBO turns it off
* GC: pause statistics through Gc.memInfo64 (10 collections, 11 major, 12 last pause ms, 13 total pause ms, 14 max pause ms, 15 seconds since the last collection, 16 compactions, 17 resets the pause totals) and the hxcpp.GcStats helper
* hxcpp.Memory reads process resident, peak and virtual memory and device total and available memory on Windows, Linux, Android, macOS and iOS (phys_footprint and os_proc_available_memory), with pressure levels, onPressure listeners and canAfford
* GC: allocation counters through Gc.memInfo64 (18 bytes handed to allocators including large blocks, 19 large bytes, 20 large allocations), with frame allocation, allocation rate and time until the next collection in hxcpp.GcStats
* Android: release builds use -fdata-sections and link with --gc-sections and --icf=safe for smaller and faster loading libraries
* Android: HXCPP_ANDROID_NO_GC_SECTIONS and HXCPP_ANDROID_NO_ICF turn those off
* Android: ThinLTO with HXCPP_OPTIMIZE_LINK_INCREMENTAL, the LTO flags are passed to the linker and the ThinLTO cache uses HXCPP_COMPILE_CACHE
* SSL: Certificate.loadDefaults finds the system CA store on Linux and Android (bundle files, /system/etc/security/cacerts and the Android 14 conscrypt APEX), so wss:// and https:// verify certificates there
* SSL: HXCPP_SSL_CA_FILE, SSL_CERT_FILE and SSL_CERT_DIR point to a custom CA store
* SSL: the default CA chain is parsed once and reused by every connection, set HXCPP_SSL_NO_CACHE to reload it each time
* Sockets: host names resolve with getaddrinfo first, which is thread safe and follows the system resolver, with gethostbyname as a fallback
* CPU: hxcpp.Cpu with core counts, max and current core frequencies, fast core detection on big.LITTLE chips, pinning the current thread to cores, thread names, thread and process CPU time, the current core and thread priority, and hxcpp.CpuLoad for the share of time a thread spends on the CPU
* Android: HXCPP_ANDROID_SHARED_STL links against libc++_shared.so instead of the static C++ runtime, for apps that already ship it with a native library such as libVLC
* Clock: hxcpp.Clock with a steady nanosecond clock, precise sleeps that learn the sleep overshoot and spin the rest, Windows timer resolution, hxcpp.FramePacer for steady frame times and hxcpp.Stopwatch with laps
* Compile cache: every object a build uses is written to usage.txt in the cache, and HXCPP_CACHE_MB and cache clear with days remove the least recently used objects first, where a restored cache kept the build time of each object and trimmed the hot ones


4.3.xx
------------------------------------------------------------

* Added support for killing processes on OS' other than Windows, Apple TV, and Apple Watch
* Added register capturing on Linux
* Added HXCPP_CPP17 define
* Added ASM and NASM support to build xml
* Added support for name and value entries to build xml
* Added tracy profiler
* Added support for Android NDKs higher than 21
* Added x86_64 support to older Android NDKs
* Added optional detaching of main thread

* Updated mbedtls to 2.28.2
* Updated sqlite to 3.40.1
* Updated zlib to 1.2.13

* Fixed SSL socket non blocking handshake throwing an exception on 64bit Windows
* Fixed Windows 64bit architecture detection
* Fixed critial error handler returning the wrong callstack
* Fixed ARM64 library names on Mac
* Fixed generational GC when used with HXCPP_ALIGN_ALLOC
* Fixed pthread structured being unaligned
* Fixed cppia crash on functions with empty bodies
* Fixed regression parsing integers which wrap around
* Fixed compilation with HXCPP_GC_DEBUG_LEVEL define
* Fixed compilation with MinGW
* Fixed enum parameters potentially returning null
* Fixed HXCPP_CLANG not being set when using clang
* Fixed pcre2 and mbedtls not being compiled with the c99 standard
* Fixed behaviour of indexOf and lastIndexOf on empty strings not aligning with other targets
* Fixed behaviour of directory reading function not aligning with other targets
* Fixed haxelib not being invoked with the current working directory

* Removed Haxe 3 support

4.3
------------------------------------------------------------

* Bug fixes
* Upgrade to 4.3 API
* Use PCRE v2

4.2
------------------------------------------------------------

* Update MIN_IOS_VERSION
* Bug fixes
* Upgrade to 4.2 API
* Fixed mysql_select_db failing for newer mariadb versions due to extra 0x00 byte after database
* Fixed mysql_close not sending COM_QUIT before closing socket

4.1.15
------------------------------------------------------------
* Added Arm64 suport on windows
* Fixed crash with zero-sized alloc and generational GC
* Fixed crash with generational GC when old objects come back to life
* Fixed compile error with @:fixed Anons and arrays (socket select)
* Fixed lastIndexOf
* Optimized some equality functions

4.1.1
------------------------------------------------------------
* Added functions for haxe 4.1 Api.
* Added HXCPP_DEBUG_LINK_AND_STRIP to preserve symbolic information when creating android release binaries.
* Added optional HXCPP_SIGNAL_THROW to convert memory errors to haxe exceptions without needing additional code
* Added string_hash_map_substr and __hxcpp_parse_substr_float/int to allow some substring processing without extra allocation

4.0.64
------------------------------------------------------------

* Upgrade buildserver to 4.01
* Better generational collection in high fragmentation case
* typeinfo include fix for MSVC
* Fix MySQL connections
* Fix bugs with HXCPP_GC_GENERATIONAL
* Add map.clear
* Better c++11 iOS support

4.0.19
------------------------------------------------------------

* Add Array.keyValueIterator
* General Utf16 string improvements
* Limit the amount of recursion in toString function
* Add float32 support to cppia
* Fix Gc race condition
* Throw exceptions according to the spec when casting
* Introduce hxcpp_smart_strings for unicode text

4.0.4
------------------------------------------------------------
* Compile Cppia against haxe 4.0 preview 4

4.0.2
------------------------------------------------------------
* Default Cppia to 64 bits on windows

4.0.1
------------------------------------------------------------
* More logic for determining the android NDK version
* Updated various opensource libraries (thanks robocoder)
* Updated version of zlib
* Updated version of sljit
* Updated version of pcre
* Updated version of sqlit3
* Updated version of mbedtls
* Some work on supporting utf16 strings (hx_smart_strings)
* Added process_kill
* Change root when calculating haxelib in build.xml files
* Fix cppia super calls across cpp boundary
* Add Array.resize
* Be consistent with mod in cppia
* Fix Sys.stderr
* Add 'embedName' file attribute to allow text to cpp conversion
* Updates for Msvc
* Updates for Xcode

3.4.188
------------------------------------------------------------
* Fix some threading crashes

3.4.185
------------------------------------------------------------
* Do not ship static libraries
* Use more lock-free structures in GC processing
* Added some documentation
* Added HXCPP_GC_SUMMARY option
* Added HXCPP_GC_GENERATIONAL option
* Added HXCPP_GC_DYNAMIC_SIZE option
* Some MSVC 2017 support
* Compile Cppia with JIT as an option by default

3.4.64
------------------------------------------------------------
* Fixed cppia native interface implementation
* Fixed debugger breakpoints
* More compatibility for inet_pton and inet_ntop
* Correct the order of thread housekeeping data

3.4.49
------------------------------------------------------------
* Fixed 2d-Arrays and unserialize

3.4.43
------------------------------------------------------------

* Added more options for code-size optimizations on android (thanks madrazo)
* Added version of stpcpy on android to allow building with platform > 21, and running on older devices
* Added some initial support for ipv6
* Experimental support for Cppia JIT
* Fixed issue with stale objects that use new pch files in cache
* Rethrowing exception now preserves stack correctly


3.4.2
------------------------------------------------------------

* Align float reads from memory for Arm architecture
* Removed some virtual functions not needed by newer versions of haxe
* Reworked the logic for compacting fragmented heaps with HXCPP_GC_MOVING
* Expose StackContext to allow inlining of allocation routine, and combine with Cppia context
* Fix some compare-with-dynamic issues
* Added WatchOs support
* Fixed for android NDK 13
* Fix Array closure equality
* Refactor the Cppia code
* Fix return codes for atomic decrease
* Fix some GC zone issues in the standard library
* Set minimum MacOS deployment target to 10.6
* Do not use typedefs for 'Int' and 'Bool' for newer api levels
* Added dll_link to create output dll
* Improved ObjC support
* Make Cppia order of operations of '+=' et al consistent with other targets
* Added NO_RECURSE flag to PCRE
* Fix bsd_signal undefines on android
* Add create/free abstract

3.3.49
------------------------------------------------------------
* Fix Dynamic != for haxe 3.2.1
* Fix Command line parsing on windows for triple quotes

3.3.45
------------------------------------------------------------
* Much better compile cache support
* Added tags to compiler flags to allow better targeting
* Added UCP support to regexp
* Added Array::fromData
* Added AtomicInt operations
* Added _hx_imod
* More improvements for tvos
* Fix blocking deque issue
* Improved native testing
* Added 'hxcpp run hxcpp cache ...' commands for managing cache
* Added cpp.Variant class for query of field values to avoid boxing
* Added more efficient version of finalizer
* Add non allocating version of __hxcpp_print
* More WinRT fixes
* Output 'HxcppConfig.h' with defines included for easier external integration
* Output list of output files if requested
* Add support functions for StdLib - alloc/free/sizeof
* Fix crash when marking stack names from GCRoots
* Add bitcode support for iOS
* Rename RegisterClass to avoid conflicts with windows
* Added 'VirtualArray' for arrays of unknown types
* Split Macros.tpl
* Added optional ShowParam to process_run
* Added inline functions for Int64 externs
* Add error check for allocating from a finalizer
* Fix null strings on Cffi Prime
* Use slow path if required for Win64 Tls
* Expand logic for detecting android toolchain from NDK name
* Remove the need for hxcpp binaries by compiling source directly into target
* Adjust the default verbosity level, and add HXCPP_VERBOSE/HXCPP_QUIET/HXCPP_SILENT
* Added some control options for copyFile directive
* Fix cppia decrement
* Add Array.removeRange, which does not require a return value
* Do not call setbuf(0) on stdin, since it messes with readLine
* Cppia now throws an error if loading fails
* Allocate EnumParam data inline to cut down on allocations
* Allow anonymous object data to be allocated inline to avoid allocations
* Add SSL library code
* Add NativeGen framework for interfaces
* Add macros to allow neater generated code
* Allow larger memory space with -D HXCPP_GC_BIG_BLOCKS
* Improve Array.join speed

3.2.205
------------------------------------------------------------
* Initial support for HXCPP_OPTIMIZE_FOR_SIZE
* Support HXCPP_DEBUG_LINK on more targets
* Support for cross compiling to windows from linux
* Added array removeAt
* Some telemety fixes (thanks Jeff)
* Check contents when comparing Dynamics with same pointer (Math.Nan!=Math.Nan)
* Numerous WinRT fixes (thanks madrazo)
* Fixed bug causing GC to crash marking constant strings (eg, resources)
* Updated default SDK for Tizen (thanks Joshua)
* Fixed command line args on linux (thanks Andy)

3.2.193
------------------------------------------------------------
* Some improvements for tvos
* Start on some GC defragging code
* Fix android thread access to GC structures
* Add socket socket_recv_from and socket_send_to
* Fixed memory leak in GC collection code
* Allow cross-compile to windows via MINGW
* Fix overflow error that meant GC would work with a too-small buffer in some cases

3.2.180
------------------------------------------------------------
* Initial support for tvos
* Change name of ObjectType to hxObjectType to avoid clashes with iOS
* Try to keep windows.h out of haxe-generated code
* Fix null access bug in array-of-array
* Create separate library for msvc 19

------------------------------------------------------------
* Try to get the pdb server working better for MSVS 2015
* So not export symbols on windows unless HXCPP_DLL_EXPORT is set (-D dll_export) - makes exe smaller
* Avoid dynamic-cast if possible when converting 2D arrays
* Some RPi fixes
* Some CFFI Prime fixes (thanks Joshua)
* Fix build tool for next version of neko
* Improve msvc cl.exe version checking for non-English environments
* Add more control over how much Gc memory is used
* Add faster(inline) thread local storage for Gc on windows.
* Add some Gc load balancing when marking large arrays with multiple threads
* Change the Gc memory layout to be a bit larger, but simpler.  This allows most of the allocation to be simplified and inlined.
* Explicitly scan registers for Gc references because the stack scanning was missing them sometimes
* Some additions to Undefine.h for windows
* When static linking using MSVC 2015, compile the libraries directly into the exe to avoid compatibility issues
* Move standard libraries into their own build.xml files
* Make it easier to change the generated output filename
* Allow targets from one build.xml file to be merged into another
* Some more work on HXCPP_COMPILE_CACHE
* Allow automatic grouping of obj files into librarys to avoid linking all the symbols in all obj files
* Add implicit conversion to referenced type from cpp.Reference
* Allow build.xml files to be imported relative to importing file
* Allow '-' in command-line defines
* Fix warnings from Hash class
* Fix setsockopt for Mac
* Support to MSVC2015
* Fix for Blackberry 10.3
* Fix debug break by linenumber
* Better objc integration (thanks Caue)
* Increase number of variables captured in closures to 20
* Initial support for telemetry (thanks Jeff)
* Align allocations for better emscripten support

------------------------------------------------------------
* Fix gc_lock error in remove_dir
* Some cppia bug fixes - enum and resources overrides
* More android atof fixes
* Improved haxelib seek logic

Haxe 3.2.0
------------------------------------------------------------

* Improve testing
* Allow dll_load path to be set programatically and simplified the dll search sequence.
* Improved cffi_prime, and added String class
* Fixed static linking of mysql5
* Moved static link code in general to cpp.link package, not hxcpp package
* URL decode now does not need to performe reallocs
* Ensure HXCPP_API_LEVEL is always defined
* Added __hxcpp_unload_all_libraries to cleanly unload dlls
* Added some utc date functions
* Better support for non-console apps in windows XP 64
* Increased use of HXCPP_DEBUG_LINK for gcc based targets
* Class 'hasField' is now more consistent with other functions/targets
* 'haxelib run hxcpp test.cppia' will run Cppia on the specified file
* Add fast-select option for sockets
* Allow code to run without HXCPP_VISIT_ALLOCS defined
* Fix debugger thread deadlocks
* Allow up to 27 dynamic arguments
* Fixes for Emscripten - byte align access and disable threads
* Allow emscripten to generate 'executables' (.js/.html) and add options for specifying memory
* Allow spaces in exe names again
* Make cpp::Struct compare via memcmp, and mark correctly
* Fix catch block in cppia
* Treat '-debug' as an alias for "-Ddebug"
* Expose ArrayBase for use with some generic or external code
* Clarify the role of 'buffer' in cffi

------------------------------------------------------------
* Only put a minimal run.n in source-control, and use this to boot hxcpp.n
* Added cpp.Struct and cpp.Reference classes, which are handy for extern classes
* Moved Class to hx namespace
* Simplified 'main' logic
* Allow new android compilers to work for old devices (thanks google)
* Correctly read hxcpp_api_level from Build.xml
* Verbose logging prints which file is being compiled
* Handle undefining the INT_ constants differently to allow std::string to still compile
* Remove entries form Options.txt that do not influence the cpp build
* Add optional destination= command-line option to allow copying the result to named file
* Static libraries will be prefixed with 'lib' now
* val_is_buffer always returns false on neko
* Add val_iter_field_vals, which is like val_iter_fields but consistent with neko
* Remove NekoApi binaries
* Add Cppia binaries
* Add Windows64 binaries
* Make compares between Dynamic and numeric types false, unless the Dynamic is actaully numeric

------------------------------------------------------------
* Even more optimizations for hashes
* Some more optimizations for small hashes
* Fix for google changing inlining in platform21 headers (atof, rand, srand)
* Re-tuned Hash for small objects too (improves Anon object perforamce)
* Reverted change that automatically threw 'BadCast'.  Now required HXCPP_STRICT_CASTS

------------------------------------------------------------
* Cached dynamic versions of small ints and 1-char-strings for speed
* Added support for weak hashes - needs latest haxe version
* Use internal hash structure for maps - now faster.  New version of haxe makes it faster still.
* Changed the way development versions are bootstrapped to avoid committing binaries
* Improved mingw support
* Dont append -debug to dll name
* Reorder xml includes to allow early parts to correctly influence older parts
* Fix busy wait in semaphore lock
* Fixed GC issue when constructing exrernal primitive objects
* Added armv7s and arm64 targets for ios
* Some fixes for neko cffi - wstring and warning for neko_init
* Fix file read (and copy) from thread

------------------------------------------------------------
* Compile fix for blackberry
* Pass on haxe_api_level
* Add -nocolor flag

------------------------------------------------------------
* Add support for prelinker
* Cygwin toolchain fix
* Add HXCPP_NO_COLOUR  and HXCPP_NO_M32
* Fix windows trace output
* Add initial support for GCWO compile
* Fix bug with losing GC references in Array.sort
* Fix bug with zombie marking
* Add support for optimised sort routines
* Add support for haxe.ds.Vector optimisation
* Add support for cpp.Pointer, cpp.NativeArray, cpp.NativeString

------------------------------------------------------------
* Add BlackBerry and Tizen binaries
* Fix issues when using names like ANDROID or IPHONE in an enum
* Added more info in verbose mode (setenv HXCPP_VERBOSE)
* Refactor build files to allow greater customisation
* Fix bug with 'lock' where some threads may not get released
* Add optimised arrays access
* Add optimised memory operations for arrays and haxe.io.Bytes
* Avoid blocking in gethostbyname
* Upgrade run tool output and layout
* Restore sys_time for windows

3.1.1
------------------------------------------------------------
* Fixed MSVC support for 64-bit targets (vc11, vc12)
* Initial work on cpp.Pointer (not fully functional)
* Fixed callstack when throwing from native function

3.1.0
------------------------------------------------------------

* VC 2013 support - used as default now
* Add winxp compatibility flags
* Allow cross-compiling from mac to linux
* Added NSString helper conversion
* Better auto-detection for android toolchain
* Allow foreign threads to easily attach and detach from GC system
* Weak references to closures keep object alive
* Added HXCPP_API_LEVEL define to allow for future compatibility
* Fixed clearing finalizers twice
* Int multiply and minus are performed with integers now
* Fix comparing +- infinities
* Use multiple threads in the mark phase of GC
* IOS now defaults cpp11 binary linkage
* Added HXCPP_VERBOSE environment var to enable extra output
* Fixed spin loop in pthread_cond_wait
* Added ability to link several .a files into a single .a file
* Removed dependence on STL runtime for supplied modules
* Renamed some directories to be more standard
* Moved some extra build files into obj directory
* Use sys.io.Process instead of Sys.command to avoid threading slowdown writing to console
* Add hxcpp.Builder to help with building multiple binaries
* Add android x86 support
* Drop pre-compiled support for everything excepth windows,mac,linux,ios and android
* Allow libraries and files to accumulated in the build.xml
* Supply pre-build lib files for static linking on supported platforms
* Support for static linking of all modules
* Support for hxcpp-debugger project
* Binaries have been removed from repo, and are built using a server
* Use build.n script to build all appropriate binaries
* Some initial support for mysql and sqlite databases
* Add free_abstract for safe releasing of data references
* Change process lauching to get better thread usage on mac
* Fix GC error in string resources
* Give obj files in libraries unique names

3.0.2
------------------------------------------------------------
* Fix Dynamic + Int logic
* Reverted linux compiler to older version
* Cast Array at call site if required
* Tweak Array.map return value

3.0.1
------------------------------------------------------------
* Added nekoapi for linux64
* Upgrade nekoapi to v2
* Added haxe vector support
* Added socket_set_fast_send
* Fixed android build
* Expanded native memory access methods
* Fix exception dump
* Added initial Emscriptm support
* Allow specification of ANDROID_HOST
* Inital work on auto-setup of win64
* Support call-site casting of Arrays


3.0.0
------------------------------------------------------------
* Support haxe3 syntax
* Added socket poll function
* Added some initial support for dll_import/dll_export
* Allow full path name when loading dynamic libraries
* Allow dynamic toString function
* Added initial support for Raspberry Pi
* Array sort now uses std::stable_sort
* Fixed Dynamic+null string output
* Fix splice size calculation
* Add object ids for use in maps
* Add map/filter functions to arrays
* GC will now collect more often when big arrays are used
* You can specify a number of args > 5 for cffi functions if you want
* Fix internal hash size variable
* Class static field list does not report super members now
* Fix casting of null to any object
* Do not read input twice in sys_getch
* Link in PCH generated obj data on msvs 2012
* Date is now consistent with UTC
* Hash 'remove' now returns correct value
* CPP native WeakRef now works, and has a 'set' function
* Fixed compile error when assigning to a base class
* Fixed compile error when using != and Dynamic
* Math/floor/ceil/trunc/min/max now pass unit tests
* More control over android sdk installation
* Regexp_match fix
* Fix val_callN CFFI

2.10.3
------------------------------------------------------------
* Added initial build support for WinRT
* Android toolchain improvements
* Minor compile fixes
* Other minor improvements

2.10.2
------------------------------------------------------------
* Fixes for BlackBerry 10 compatibility
* Fixes for iOS 6 compatibility
* CFFI improvements
* Minor Linux improvements
* Minor OS X improvements

2.10.1
------------------------------------------------------------
* Fix trace() output
* Clang options for OS X compiler
* Small fixes

2.10.0
------------------------------------------------------------
* GC upgrades - moving/defragging/releasing
* Built-in profiler
* Build-in debugger
* Fix mac ndll finding bug
* Add Int32 member functions
* Clang options for ios compiler
* Add a few pre-boxed constants
* Some general bug fixes

2.09.3
------------------------------------------------------------
* Fix Xml enum usage

2.09.2
------------------------------------------------------------
* Resolve library paths when launching Mac apps from Finder
* Compile fix for the BlackBerry toolchain
* Fix interface comparison
* Fix api_val_array_value for NekoApi
* Add workaround for optional Strings in interfaces 
* Tweak the timing og the GC run
* Remove setProperty conditional compiles
* String charCodeAt only returns positive values
* Fix modulo for negative numbers
* Remove extra space from array output
* Treat '.' and '_' as literals in urlEncode
* Dynamically generated, 0 param, enum instances match the static version


2.09
------------------------------------------------------------
* Improved precision in random implementations
* Added some experimental support for float32
* Added some experimental support for generic getProcAddress
* String::fromCharCode generates single-byte strings
* Fix method compares
* Plug memory leak in finalizers
* Fix debug link flags
* Separate get/SetField from get/setProperty
* Added Null<T> for optional parameters

2.08.3
------------------------------------------------------------
* Actually add blackberry toolchain

2.08.2
------------------------------------------------------------
* Add blackberry support
* Add armv7 options
* Support new xcode layout
* Fix const qualifiers on interface functions
* Fix webOS obj directory

2.08.1
------------------------------------------------------------
* Fix Math.random returning 1.0 sometimes
* Std.is( 2.0, Int ) is now true
* Make static library building more separated - refactor defines to control this 
* Do not use @files for linking on mac
* toString on Anon objects will now get called
* Fix fast memory access with --no-inline
* Android tool host now set to linux-x86
* Allow use of __compare as operator== overload
* Add toNativeInt
* Add weak references
* Implement some neko/cffi compatibility operations
* Fix mac deployment using environment variable
* Fix reentrant mutexes
* Do not explicitly specify version of g++
* Speedup some code by avoiding dynamic_cast if possible
* Some fixes to allow Android multi-threading in normal operation

2.08
------------------------------------------------------------
* Do not create a new class definition for each member function
* Allow 5 fast and up to 20 slow dynamic function arguments
* Support utf8 class
* Added "Fast Memory" API similar to flash
* Added support for webOS
* Fix uncompress buffers
* Added file to undefined pesky processor macros
* Setup default config in user area
* Auto-detect msvc and iphone version
* Force compilation for mac 10.5
* Some support for cygwin compilers
* Remove Boehm GC as an option
* Integrate properly now with Android ndk-r6
* Make Int32 pass haxe unit tests (shift/modulo)
* Fix bug in "join"
* Fix bug with marking the "this" pointer in closures
* Fix bug with returning NAN from parseFloat
* Fix linux link flags
* Fix bug where string of length 0 would be null
* Made String cca return value consistent
* Added control over @file syntax
* Removed need for nekoapi.ndll
* Allow for neko.so to end in ".0"

2.07
------------------------------------------------------------
* Added initial support for Mac64, Linux64, MinGW and GPH and refactored build tool.
* Return the count of traced objects
* Fix interface operator ==
* Initial work on msvc10 batch file
* Add bounds check on String.cca
* Build static libraries, if requrested
* Added exe stripping
* Added val_field_name, val_iter_fields
* Fixed nekoapi string length
* Fixed Sys.args

2.06.1
------------------------------------------------------------
* Close files if required in GC
* Added fix for File.write
* Fixed String UTF8 Encode
* Nekoapi is now a "ndll", not a "dso".
* Fix array compile issue on linux
* Fix stack setting on firced collect

2.06.0
------------------------------------------------------------
* Updates to match haxe 2.06 compiler features
* Numerous bug fixes
* Add additional context to GC collection process
* Swapped from wchar_t* to utf8 char*
* Added templated iterators
* Use strftime for Dates
* Fix socket select and "_s" members
* Seed Math.random
* Fixed dynamic integer compare
* Added __hxcpp_obj_id
* Added some Android support

2.05.1
------------------------------------------------------------
* Updated windows nekoapi.dll binary
* Added -m32 compile flags to force 32 bit

2.05.0
------------------------------------------------------------

* Default to IMMIX based internal garbage collection.
* Reorginised files - split big ones, and moved common ones out of "runtime".
* Put internal classes in "hx" namespace, or HX_ prefix for macros.
* Remove multiple-inheritance, and use delegation instead.
* Write "Options.txt" from compiler so dependency can be determined.
* Require -D HXCPP_MULTI_THREADED for multi-threaded classes - to avoid overhead if not required.
* Build thread code into executable for better control.
* Fix return values of parseINt/parseFloat.
* Added comprehensive list of reserved member names.
* Put if/else statements in blocks.
* Added assert, NULL, LITTLE_ENDIAN, BIG_ENDIAN as keywords.
* Added control over how fast-cffi routines are created by requiring cpp.rtti.FastIntergerLookup to be "implemented".
* Construct anonymous object fields in deterministic (as declared) order.
* Fix code generation for some complex inline cases.
* Added cpp.zip.Compress
* Change "Reflect" class to be more standard
* Use array of dynamics for StringBuf.
* Fix setting of attributes in XML nodes.

Build-tool:
* Allow multiple build threads (via setenv HXCPP_COMPILE_THREADS N) for faster building on multi-code boxes.
* Added FileGroup dependencies
* Added pre-compiled headers (windows only, at the moment since gcc seems buggy)


1.0.7
-----------------
Changelog starts.
