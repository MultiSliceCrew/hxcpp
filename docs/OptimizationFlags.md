Optimization flags
------------------

These defines are off by default. Pass them with `-D` or set them in `.hxcpp_config.xml`.

| Define | Platforms | Effect |
| --- | --- | --- |
| `HXCPP_OPTIMIZE_SPEED` | Linux, macOS, MinGW, Android (clang), iOS | Builds release code with `-O3` instead of `-O2` |
| `HXCPP_NATIVE_ARCH` | Linux, MinGW | Adds `-march=native`, so the build only runs on CPUs like the one that built it. Ignored when cross compiling |
| `HXCPP_GC_SECTIONS` | Linux | Puts every function and variable in its own section and lets the linker drop the unused ones, which makes release binaries smaller |
| `HXCPP_OPTIMIZE_LINK` | Linux | Link time optimization now also passes `-flto` to the Linux linkers, which GCC needs for it to take effect |
| `HXCPP_PCH` | All GCC and Clang toolchains, MSVC | Precompiles `hxcpp.h` once and reuses it for every generated file, so fresh builds compile faster |
| `HXCPP_LINKER=name` | Linux, MinGW, Android, macOS, iOS | Links with another linker through `-fuse-ld`, for example `lld`, `mold` or `gold`, which link big games much faster than the default `ld` |
| `HXCPP_PGO_GENERATE` | All GCC and Clang toolchains | Builds with profiling (`-fprofile-generate`). Play the game for a while and it writes the profile when it closes |
| `HXCPP_CCACHE` | All toolchains | Runs every compile through `sccache` or `ccache`, whichever is in `PATH`. Unchanged files come from the cache, even after a clean build or on a CI runner that restores the cache folder |
| `HXCPP_COMPILER_LAUNCHER=program` | All toolchains | Same as `HXCPP_CCACHE` with a chosen program (also read from the environment) |
| `HXCPP_FAST_LINK` | Linux, MinGW, macOS, iOS | Picks the fastest linker installed (`mold`, then `lld`, then `gold` on Linux) when `HXCPP_LINKER` is not set |
| `HXCPP_SPLIT_DWARF` | Linux, Android | Writes debug info to separate `.dwo` files (`-gsplit-dwarf`), so debug builds link faster |
| `HXCPP_PGO_USE=path` | All GCC and Clang toolchains | Builds with the profile from `HXCPP_PGO_GENERATE` (`-fprofile-use`): a folder of `.gcda` files for GCC, a `.profdata` file for Clang. The hot code gets faster |

`HXCPP_OPTIMIZE_SPEED` also adds `-fno-math-errno` (math functions no longer set `errno`, so calls like `sqrt` can be inlined) and, on Linux, `-fno-semantic-interposition`. On MSVC 2022 it adds `/Ob3` for more inlining.

GCC and Clang compilers now use `-pipe` by default, so they pass data between compile stages in memory instead of temporary files. Define `HXCPP_NO_PIPE` to turn it off.

Android release libraries already use `--gc-sections`, safe identical code folding and ThinLTO when `HXCPP_OPTIMIZE_LINK_INCREMENTAL` is set.

With `HXCPP_CCACHE` and `HXCPP_PCH` together, `CCACHE_SLOPPINESS` is set for precompiled headers when it is not already set.
