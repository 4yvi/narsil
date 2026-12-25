#!/usr/bin/env bash
# Builds an ad-hoc signed Narsil.app into ./dist.   Usage: scripts/package.sh [--install | version]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/dist/Narsil.app"

VERSION="0.1.0"
if [[ -n "${1:-}" && "${1:-}" != "--install" ]]; then VERSION="$1"; fi

cd "$ROOT"
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp Resources/AppIcon.icns LICENSE THIRD_PARTY_NOTICES.md "$APP_DIR/Contents/Resources/"
cp -R LICENSES "$APP_DIR/Contents/Resources/"
cp "$BIN_DIR/Console" "$APP_DIR/Contents/MacOS/Console"
# Without the debug map, which names the files and folders of the machine that built it.
strip -S "$APP_DIR/Contents/MacOS/Console"
find "$BIN_DIR" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP_DIR/Contents/Resources/" \;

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

codesign --force --sign - "$APP_DIR"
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
