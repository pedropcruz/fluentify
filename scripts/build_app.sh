#!/usr/bin/env bash
# Build Fluentify.app — a distributable macOS application bundle from the
# SwiftPM executable target. Optionally installs into /Applications/.
#
# Usage:
#   scripts/build_app.sh           # build + install (default)
#   INSTALL=0 scripts/build_app.sh # build only, no /Applications copy

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/Fluentify.app"
EXE_NAME="Fluentify"
BUNDLE_ID="pt.solofounder.fluentify"
VERSION="1.0.0"

cd "$ROOT"

echo "→ Building release binary..."
swift build -c release --product FluentifyApp

BIN_DIR="$(swift build -c release --product FluentifyApp --show-bin-path)"
BIN="$BIN_DIR/FluentifyApp"
if [ ! -x "$BIN" ]; then
    echo "✖ Release binary not found at $BIN"
    exit 1
fi

echo "→ Assembling $APP..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$EXE_NAME"
chmod +x "$APP/Contents/MacOS/$EXE_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDisplayName</key><string>Fluentify</string>
    <key>CFBundleExecutable</key><string>$EXE_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Fluentify</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "→ Ad-hoc code signing..."
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "✔ Built: $APP"

if [ "${INSTALL:-1}" = "1" ]; then
    echo "→ Installing to /Applications/Fluentify.app..."
    rm -rf "/Applications/Fluentify.app"
    cp -R "$APP" "/Applications/Fluentify.app"
    echo "✔ Installed: /Applications/Fluentify.app"
fi
