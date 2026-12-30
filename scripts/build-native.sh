#!/usr/bin/env bash
# Puts ONNX Runtime, as Microsoft has built it, into ./Vendor (not committed). The helper that dictates with GigaAM
# needs it; without it the app dictates with Apple's recognition only.
# Needs: Xcode, Apple Silicon.   Usage: scripts/build-native.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/.build-native"
VENDOR="$ROOT/Vendor"
VERSION=1.32.0
NAME="onnxruntime-osx-arm64-$VERSION"
SHA256=8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043
ARCHIVE="$WORK/$NAME.tgz"

[ "$(uname -m)" = "arm64" ] || { echo "Apple Silicon is required." >&2; exit 1; }

mkdir -p "$WORK" "$VENDOR"
if [ ! -f "$ARCHIVE" ]; then
    curl -fsSL --max-time 900 -o "$ARCHIVE.part" \
        "https://github.com/microsoft/onnxruntime/releases/download/v$VERSION/$NAME.tgz"
    mv "$ARCHIVE.part" "$ARCHIVE"
fi
echo "$SHA256  $ARCHIVE" | shasum -a 256 -c - >/dev/null || { echo "$ARCHIVE is not the expected file" >&2; exit 1; }

STAGE="$WORK/stage"
rm -rf "$STAGE" "$VENDOR/onnxruntime.xcframework"
mkdir -p "$STAGE/unpacked" "$STAGE/lib" "$STAGE/headers/OnnxRuntimeC"
tar -xzf "$ARCHIVE" -C "$STAGE/unpacked"
S="$STAGE/unpacked/$NAME"
# Named like its install name, so that the loader finds it.
cp "$S/lib/libonnxruntime.$VERSION.dylib" "$STAGE/lib/libonnxruntime.1.dylib"
cp "$S"/include/{onnxruntime_c_api,onnxruntime_ep_c_api,onnxruntime_error_code}.h "$STAGE/headers/OnnxRuntimeC/"
cat > "$STAGE/headers/OnnxRuntimeC/module.modulemap" <<'MODULEMAP'
module OnnxRuntimeC {
    header "onnxruntime_c_api.h"
    export *
}
MODULEMAP
xcodebuild -create-xcframework -library "$STAGE/lib/libonnxruntime.1.dylib" -headers "$STAGE/headers" \
    -output "$VENDOR/onnxruntime.xcframework" >/dev/null

echo "Built: $VENDOR/onnxruntime.xcframework"
