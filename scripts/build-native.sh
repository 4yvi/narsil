#!/usr/bin/env bash
# Puts two libraries into ./Vendor (not committed): ONNX Runtime, as Microsoft has built it, for the helper that
# dictates with GigaAM, and audio.cpp, built here with nothing but GigaEdge, for the one that reads aloud with it.
# Without them the app dictates with Apple's recognition and reads with the voices of macOS.
# Needs: Xcode, git, cmake, Apple Silicon.   Usage: scripts/build-native.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.build-native"
VENDOR="$ROOT/Vendor"

[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ] || { echo "Apple Silicon is required." >&2; exit 1; }
command -v cmake >/dev/null || { echo "cmake is required: brew install cmake" >&2; exit 1; }

mkdir -p "$WORK" "$VENDOR"

# A library with its headers as the module $3, in the form the manifest takes.   pack NAME DYLIB MODULE HEADER...
pack() {
    local name="$1" library="$2" module="$3" stage="$WORK/stage-$1"
    shift 3
    rm -rf "$stage" "$VENDOR/$name.xcframework"
    mkdir -p "$stage/$module"
    cp "$@" "$stage/$module/"
    printf 'module %s {\n    header "%s"\n    export *\n}\n' "$module" "$(basename "$1")" > "$stage/$module/module.modulemap"
    xcodebuild -create-xcframework -library "$library" -headers "$stage" -output "$VENDOR/$name.xcframework" >/dev/null
    echo "Built: $VENDOR/$name.xcframework"
}

# --- ONNX Runtime

VERSION=1.32.0
NAME="onnxruntime-osx-arm64-$VERSION"
SHA256=8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043
ARCHIVE="$WORK/$NAME.tgz"

if [ ! -f "$ARCHIVE" ]; then
    curl -fsSL --max-time 900 -o "$ARCHIVE.part" \
        "https://github.com/microsoft/onnxruntime/releases/download/v$VERSION/$NAME.tgz"
    mv "$ARCHIVE.part" "$ARCHIVE"
fi
echo "$SHA256  $ARCHIVE" | shasum -a 256 -c - >/dev/null || { echo "$ARCHIVE is not the expected file" >&2; exit 1; }
rm -rf "${WORK:?}/$NAME"
tar -xzf "$ARCHIVE" -C "$WORK"
S="$WORK/$NAME"
# Named like its install name, so that the loader finds it.
cp "$S/lib/libonnxruntime.$VERSION.dylib" "$WORK/libonnxruntime.1.dylib"
pack onnxruntime "$WORK/libonnxruntime.1.dylib" OnnxRuntimeC \
    "$S"/include/{onnxruntime_c_api,onnxruntime_ep_c_api,onnxruntime_error_code}.h

# --- audio.cpp 0.9.9

COMMIT=488cdc6f4b2e16ce01f000c5d93e717e70c0ff76
SOURCE="$WORK/audio.cpp"
BUILD="$WORK/audio.cpp-build"

# The name of a commit is the sum of all that is in it: git takes nothing else for it.
[ -d "$SOURCE/.git" ] || git init -q "$SOURCE"
git -C "$SOURCE" cat-file -e "$COMMIT^{commit}" 2>/dev/null ||
    git -C "$SOURCE" fetch -q --depth 1 https://github.com/0xShug0/audio.cpp.git "$COMMIT"
git -C "$SOURCE" -c advice.detachedHead=false checkout -q --force "$COMMIT"

# cmake itself may be an Intel program, hence the architecture. No names of folders of this machine in the library.
cmake -S "$SOURCE" -B "$BUILD" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_APPLE_SILICON_PROCESSOR=arm64 \
    -DAUDIOCPP_MODEL_SET=custom -DAUDIOCPP_MODELS=gigaedge_tts \
    -DAUDIOCPP_BUILD_C_API=ON -DAUDIOCPP_DEPLOYMENT_BUILD=ON \
    -DENGINE_ENABLE_METAL=OFF -DENGINE_ENABLE_OPENMP=OFF -DENGINE_ENABLE_ANE=OFF -DENGINE_ENABLE_NATIVE_CPU=OFF \
    -DCMAKE_C_FLAGS="-ffile-prefix-map=$WORK=." -DCMAKE_CXX_FLAGS="-ffile-prefix-map=$WORK=." >/dev/null
cmake --build "$BUILD" --target audiocpp -j 6 >/dev/null
cp "$BUILD/bin/libaudiocpp.0.dylib" "$WORK/libaudiocpp.0.dylib"
strip -x "$WORK/libaudiocpp.0.dylib"
pack audiocpp "$WORK/libaudiocpp.0.dylib" AudioCppC "$SOURCE/include/audiocpp.h"
