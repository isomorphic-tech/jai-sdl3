#!/bin/sh
# Builds SDL3 from its official sources for this OS and copies the libraries and headers into place.
#   ./build.sh          (Git Bash on Windows, Terminal on macOS, a shell on Linux)
# Then run "jai generate.jai" on the same OS to regenerate the bindings.
#
# Sources are cloned at a pinned tag into external/ (gitignored). CMake builds go to .build/.

set -e
cd "$(dirname "$0")"

SDL_URL=https://github.com/libsdl-org/SDL.git
SDL_TAG=release-3.4.22
SDL_COMMIT=4efb4a0d95e8187a77f2574d197e6843e483c5bf

SDL_DIR=external/SDL

# Clone the tag once and check it's the commit we reviewed
if [ ! -d "$SDL_DIR" ]; then
    git clone --filter=blob:none --no-checkout "$SDL_URL" "$SDL_DIR"
    git -C "$SDL_DIR" checkout --quiet "$SDL_TAG"
fi

commit=$(git -C "$SDL_DIR" rev-parse HEAD)
if [ "$commit" != "$SDL_COMMIT" ]; then
    echo "$SDL_TAG is at $commit and not the expected $SDL_COMMIT" >&2
    exit 1
fi

# Build the Linux library in a pinned Ubuntu container from any OS with Docker
#   ./build.sh linux
#   JAI_COMPILER=/path/to/jai/compiler ./build.sh linux     (also generates the Linux bindings)
# The packages are the ones SDL's Linux readme lists and SDL loads them at runtime when present
LINUX_IMAGE=ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb
LINUX_PACKAGES="git ca-certificates build-essential cmake pkg-config libasound2-dev libpulse-dev libx11-dev libxext-dev
    libxrandr-dev libxcursor-dev libxfixes-dev libxi-dev libxss-dev libxtst-dev libxkbcommon-dev libdrm-dev libgbm-dev
    libgl1-mesa-dev libgles2-mesa-dev libegl1-mesa-dev libdbus-1-dev libibus-1.0-dev libudev-dev libpipewire-0.3-dev
    libwayland-dev libdecor-0-dev"

if [ "$1" = linux ]; then
    host_dir=$(pwd -W 2>/dev/null || pwd)
    set -- -v "$host_dir:/sdl"

    generate=""
    if [ -n "$JAI_COMPILER" ]; then
        jai_dir=$(cd "$JAI_COMPILER" && (pwd -W 2>/dev/null || pwd))
        set -- "$@" -v "$jai_dir:/jai"
        generate="&& /jai/bin/jai-linux generate.jai"
    fi

    # Join the package lines into one and keep Git Bash from rewriting the container paths
    packages=$(echo $LINUX_PACKAGES)
    MSYS_NO_PATHCONV=1 docker run --rm "$@" -w /sdl "$LINUX_IMAGE" sh -c "
        apt-get update -qq &&
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $packages > /dev/null &&
        git config --global --add safe.directory '*' &&
        ./build.sh $generate"
    exit
fi

COMMON="-DCMAKE_BUILD_TYPE=Release -DSDL_TEST_LIBRARY=OFF -DSDL_EXAMPLES=OFF -DSDL_TESTS=OFF"

# Configure and build one CMake tree
build() {
    name=$1
    shift
    cmake -S "$SDL_DIR" -B ".build/$name" $COMMON "$@"
    cmake --build ".build/$name" --config Release --parallel "$JOBS"
}

case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
        JOBS=$(nproc)

        # Static C runtime so the DLL needs no VC++ redistributable
        build windows-x64 -G "Visual Studio 17 2022" -A x64 \
            -DSDL_SHARED=ON -DSDL_STATIC=OFF \
            -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded

        mkdir -p windows/bin/x64
        cp .build/windows-x64/Release/SDL3.dll .build/windows-x64/Release/SDL3.lib windows/bin/x64/
        ;;

    Darwin)
        JOBS=$(sysctl -n hw.ncpu)
        MAC="-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0"

        # The universal dylib ships and the static library only lets the generator find symbols
        build macos-shared $MAC -DSDL_SHARED=ON -DSDL_STATIC=OFF
        build macos-static $MAC -DSDL_SHARED=OFF -DSDL_STATIC=ON

        mkdir -p macos/bin/arm64
        cp ".build/macos-shared/libSDL3.0.dylib" macos/bin/arm64/libSDL3.0_dynamic.dylib
        install_name_tool -id @rpath/libSDL3.0.dylib macos/bin/arm64/libSDL3.0_dynamic.dylib
        rm -f macos/bin/arm64/libSDL3.0.a
        ;;

    Linux)
        JOBS=$(nproc)

        build linux-x64 -DSDL_SHARED=ON -DSDL_STATIC=OFF

        mkdir -p linux/bin/x64
        cp -L ".build/linux-x64/libSDL3.so.0" linux/bin/x64/libSDL3.so
        ;;

    *)
        echo "Windows, macOS and Linux only." >&2
        exit 1
        ;;
esac

# Headers from the same sources the libraries were built from
rm -rf include
mkdir -p include
cp -R "$SDL_DIR/include/SDL3" include/SDL3
cp "$SDL_DIR/LICENSE.txt" include/SDL3/LICENSE.txt

echo "Built SDL $SDL_TAG"
