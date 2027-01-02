#!/usr/bin/env bash
# Builds and signs Narsil.app into ./dist.   Usage: scripts/package.sh [--install | version]
# SIGN_IDENTITY picks the certificate. Without it the signature is ad hoc.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/dist/Narsil.app"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

VERSION="0.10.0"
if [[ -n "${1:-}" && "${1:-}" != "--install" ]]; then VERSION="$1"; fi

cd "$ROOT"
# The manifest looks into ./Vendor. A cached one would not notice that something has come there or gone.
swift build -c release --manifest-cache none
BIN_DIR="$(swift build -c release --manifest-cache none --show-bin-path)"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp Resources/AppIcon.icns LICENSE THIRD_PARTY_NOTICES.md "$APP_DIR/Contents/Resources/"
cp -R LICENSES "$APP_DIR/Contents/Resources/"
cp "$BIN_DIR/Console" "$APP_DIR/Contents/MacOS/Console"
# Without the debug map, which names the files and folders of the machine that built it.
strip -S "$APP_DIR/Contents/MacOS/Console"
find "$BIN_DIR" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP_DIR/Contents/Resources/" \;

# The programs that dictate with GigaAM and read with GigaEdge, each with its library beside it.   helper NAME LIBRARY DYLIB
helpers=()
helper() {
    local name="$1" from="Vendor/$2.xcframework/macos-arm64/$3"
    local program="$APP_DIR/Contents/MacOS/$name" library="$APP_DIR/Contents/Frameworks/$3"
    if [[ ! -f "$from" ]]; then
        echo "No Vendor/$2.xcframework, see scripts/build-native.sh: this app goes without $name." >&2
        return
    fi
    mkdir -p "$APP_DIR/Contents/Frameworks"
    cp "$from" "$library"
    cp "$BIN_DIR/$name" "$program"
    strip -S "$program"
    # Only the folder in the app: the others are those of the machine that built it.
    otool -l "$program" | awk '$1 == "cmd" { isPath = $2 == "LC_RPATH" } isPath && $1 == "path" { sub(/^ *path /, ""); sub(/ \(offset [0-9]+\)$/, ""); print }' |
        while IFS= read -r path; do install_name_tool -delete_rpath "$path" "$program" 2>/dev/null; done
    install_name_tool -add_rpath @executable_path/../Frameworks "$program" 2>/dev/null
    helpers+=("$name")
}
helper narsil-speech onnxruntime libonnxruntime.1.dylib
helper narsil-voice audiocpp libaudiocpp.0.dylib
if [[ -f "$APP_DIR/Contents/MacOS/narsil-speech" ]]; then cp Resources/gigaam_v4.onnx "$APP_DIR/Contents/Resources/"; fi
# ONNX Runtime comes built by others and is left out of this.
for file in "$APP_DIR"/Contents/MacOS/narsil-* "$APP_DIR"/Contents/Frameworks/libaudiocpp*; do
    [[ -f "$file" ]] || continue
    if strings -a "$file" | grep -F /Users/ >&2; then
        echo "$(basename "$file") still names folders of this machine." >&2
        exit 1
    fi
done

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Narsil</string>
    <key>CFBundleIdentifier</key><string>io.github.4yvi.Narsil</string>
    <key>CFBundleExecutable</key><string>Console</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>Narsil listens only while you dictate with the microphone button. Speech is turned into text on this Mac.</string>
</dict>
</plist>
PLIST

# From the inside out: the signature of the app covers those of its libraries and helpers.
for library in "$APP_DIR"/Contents/Frameworks/*.dylib; do
    if [[ -f "$library" ]]; then codesign --force --sign "$SIGN_IDENTITY" "$library"; fi
done
for name in ${helpers[@]+"${helpers[@]}"}; do
    codesign --force --identifier "io.github.4yvi.Narsil.$name" --sign "$SIGN_IDENTITY" "$APP_DIR/Contents/MacOS/$name"
done
codesign --force --sign "$SIGN_IDENTITY" "$APP_DIR"
codesign --verify --strict --deep "$APP_DIR"
if [[ "${1:-}" == "--install" ]]; then
    # Removed first: writing over the files of a running app can crash it.
    rm -rf /Applications/Narsil.app
    ditto "$APP_DIR" /Applications/Narsil.app
    # One copy only, or Spotlight may start the one in the build folder.
    rm -rf "$APP_DIR"
    APP_DIR=/Applications/Narsil.app
else
    # The disk image and the archive for releases.
    STAGE="$(mktemp -d)"
    trap 'rm -rf "$STAGE"' EXIT
    cp -R "$APP_DIR" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -quiet -ov -volname Narsil -srcfolder "$STAGE" -format UDZO "$ROOT/dist/Narsil-$VERSION.dmg"
    ditto -c -k --keepParent "$APP_DIR" "$ROOT/dist/Narsil-$VERSION.zip"
fi
echo "Built: $APP_DIR"
