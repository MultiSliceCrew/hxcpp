Optimization flags
------------------

These defines are off by default. Pass them with `-D` or set them in `.hxcpp_config.xml`.

| Define | Platforms | Effect |
| --- | --- | --- |
| `HXCPP_OPTIMIZE_SPEED` | Linux, macOS, MinGW, Android (clang), iOS | Builds release code with `-O3` instead of `-O2` |
| `HXCPP_NATIVE_ARCH` | Linux, MinGW | Adds `-march=native`, so the build only runs on CPUs like the one that built it. Ignored when cross compiling |
| `HXCPP_GC_SECTIONS` | Linux | Puts every function and variable in its own section and lets the linker drop the unused ones, which makes release binaries smaller |
| `HXCPP_OPTIMIZE_LINK` | Linux | Link time optimization now also passes `-flto` to the Linux linkers, which GCC needs for it to take effect |

Android release libraries already use `--gc-sections`, safe identical code folding and ThinLTO when `HXCPP_OPTIMIZE_LINK_INCREMENTAL` is set.
