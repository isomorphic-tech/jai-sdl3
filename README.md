# jai-sdl3

Jai bindings for [SDL3 v3.4.22](https://github.com/libsdl-org/SDL/releases/tag/release-3.4.22) using the Bindings Generator.

The bundled libraries and headers are built by `build.sh` from SDL's official sources at a pinned tag and commit, see [Building](#building).

These bindings are 'pure', we don't add or change the interface to SDL3.

## Installation

Copy this into your modules folder, then:

- **Windows**: Copy `windows/bin/x64/SDL3.dll` next to your executable. Only x64 is bundled.
- **Linux**: By default uses the prebuilt x64 binary bundled in `linux/bin/x64/`. Pass `USE_SYSTEM_LIBRARY=true` to link against the system `libSDL3.so.0` instead. See the [Linux note](#linux-note) below for details on both options.
- **MacOS**: Copy the universal x64 and arm64 library `macos/bin/arm64/libSDL3.0_dynamic.dylib` next to your executable as `libSDL3.0.dylib` (thanks to @4iwen).

SDL supports a ton of platforms, so adding support for things like Android/iOS/etc should be possible.

### Copying the library in your build script

Rather than requiring users to install SDL3 separately, your `first.jai` (or equivalent build metaprogram) can copy the bundled library next to your executable automatically. The Jai linker sets `-rpath='$ORIGIN'` on Linux, so a library placed next to the executable is found at runtime without a system install.

```jai
// Add near the top of build(), after set_working_directory(), before compilation.
// Copies the SDL3 runtime library from the module into the project root if not present.
{
    #if OS == .WINDOWS {
        sdl3_src :: "modules/SDL3/windows/bin/x64/SDL3.dll";
        sdl3_dst :: "SDL3.dll";
    } else #if OS == .LINUX {
        sdl3_src :: "modules/SDL3/linux/bin/x64/libSDL3.so";
        sdl3_dst :: "libSDL3.so.0";
    } else #if OS == .MACOS {
        sdl3_src :: "modules/SDL3/macos/bin/arm64/libSDL3.0_dynamic.dylib";
        sdl3_dst :: "libSDL3.0.dylib";
    }
    if !file_exists(sdl3_dst) {
        if !copy_file(sdl3_src, sdl3_dst) {
            compiler_report(tprint("Could not copy SDL3 library from '%' to '%'.", sdl3_src, sdl3_dst), mode=.ERROR_CONTINUABLE);
        }
    }
}
```

`file_exists` and `copy_file` are both from Jai's `File_Utilities` module. Add `SDL3.dll`, `libSDL3.so.0`, and `libSDL3.0.dylib` to your `.gitignore` since they are derived outputs.

### Linux Note

SDL3 does not ship prebuilt Linux binaries in its official releases. Two options are available:

**Option A — bundled library (default)**

Add the "Copying the library..." snippet above to your build script, then import SDL3 as follows:

```jai
#import "SDL3";
```

The bundled binary is copied next to your executable at build time; the Jai linker sets `-rpath='$ORIGIN'` so the dynamic linker finds it at runtime without a system install.

**Option B — system library**

You can install SDL3 system-wide using a package manager, or install from the bundled binary like this:

```sh
sudo cp linux/bin/x64/libSDL3.so /usr/local/lib/libSDL3.so.0
sudo ldconfig
```

If you install via a package manager, be aware of what version you're installing and whether it's different from the one whose bindings are provided here.

Import SDL3 as follows:

```jai
#import "SDL3"(USE_SYSTEM_LIBRARY=true);
```

If you use this method you don't need to copy the library next to your executable using the "Copying the library..." snippet above.

The bundled `libSDL3.so` is built in an Ubuntu 22.04 container and needs glibc 2.34 or newer. It links only libc and libm and loads X11, Wayland, audio and the rest at runtime when they're installed.

The file is named `libSDL3.so` (the *linker name*) because Jai's `#library` appends `.so`. At runtime the executable looks for the SONAME `libSDL3.so.0`, so copy it next to the executable under that name.

## Building

`build.sh` clones SDL at the pinned `SDL_TAG` into `external/`, checks it's at `SDL_COMMIT` and builds it with CMake into `.build/`. It copies the libraries into `<os>/bin/` and the headers into `include/`. Then `generate.jai` regenerates the bindings.

| OS | Run | Needs |
|---|---|---|
| Windows x64 | `./build.sh` in Git Bash, then `jai generate.jai` | Git, CMake, Visual Studio 2022 |
| macOS universal | `./build.sh`, then `jai generate.jai` | Git, CMake, Xcode command line tools |
| Linux x64 | `JAI_COMPILER=/path/to/jai/compiler ./build.sh linux` from any OS | Git, Docker |

The Windows DLL links the C runtime statically so it needs no VC++ redistributable. It's a release build without debug symbols.

On macOS the generator can't read symbols from a dylib, so `build.sh` also builds a static library that stays in `.build/macos-static` for the generator. Only the dylib ships.

The Linux build runs in a pinned `ubuntu:22.04` image with the packages SDL's Linux readme lists. With `JAI_COMPILER` set it mounts that folder and generates `linux/linux.jai` in the same container.

To move to a new SDL release, update `SDL_TAG` and `SDL_COMMIT` in `build.sh` and rebuild on each OS.

## Callbacks API

We have exposed `SDL_EnterAppMainCallbacks` in order to hook into the callback API. This does **not** require the callbacks to be #c_call! Also, you can name the functions whatever you prefer, the following example uses the "standard" names.

```jai
    main :: ()
    {
        SDL_EnterAppMainCallbacks(SDL_AppInit, SDL_AppIterate, SDL_AppEvent, SDL_AppQuit);
    }
```

## Notes

Due to current limitations in the bindings generator, especially around nested macros, some enums (e.g. `SDL_WINDOW_...`) and macros (e.g. `SDL_WINDOWPOS_UNDEFINED`) don't get generated by default.

To fix this we hardcode some code in `generate.jai` that gets put at the top of the generated bindings file. As the bindings generator matures we should be able to get incrementally get rid of these until the bindings are fully automated.

## Vulkan support

Vulkan is supported, but you have to import a Vulkan binding on your own. You can either use the stock vulkan binding by JBlow, generate your own vulkan binding using the binding generator, or use a binding generate from vk.xml like [this](https://github.com/drshapeless/vulkan-jai-binding).

The vulkan support is default to be off. You can generate a binding with vulkan using command line args.

```
jai generate.jai - -vulkan
```

## Contribution

Want to support a new platform or found some missing enums/macros not generated? please feel free to send a PR!

To support a new platform check `generate.jai` and replicate what's done in the Windows/Linux section for your platform, then run `jai generate.jai`.
