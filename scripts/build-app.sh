#!/bin/bash
# Builds Snapline.app into ./build from source.
# Usage: scripts/build-app.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/Snapline.app"
VERSION="2.0.0"

if [ -z "${SDKROOT:-}" ]; then
  if ! swift build --disable-sandbox -c "$CONFIG" --triple arm64-apple-macosx14.0 >&2; then
    FALLBACK="$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1 || true)"
    if [ -z "$FALLBACK" ]; then exit 1; fi
    export SDKROOT="$FALLBACK"
    swift build --disable-sandbox -c "$CONFIG" --triple arm64-apple-macosx14.0 >&2
  fi
else
  swift build --disable-sandbox -c "$CONFIG" --triple arm64-apple-macosx14.0 >&2
fi

BIN="$(swift build --disable-sandbox -c "$CONFIG" --triple arm64-apple-macosx14.0 --show-bin-path)/Snapline"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/NativeHost"
cp "$BIN" "$APP/Contents/MacOS/Snapline"

WORK="$(mktemp -d)"
swift scripts/make-icon.swift "$WORK/icon.png"
ICONSET="$WORK/Snapline.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$WORK/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$WORK/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Snapline.icns"
rm -rf "$WORK"

cp -R ChromeExtension "$APP/Contents/Resources/"
cp NativeHost/snapline_host.py "$APP/Contents/Resources/NativeHost/"

LANGUAGES=""
for dir in Sources/Snapline/Resources/*.lproj; do
  cp -R "$dir" "$APP/Contents/Resources/"
  LANGUAGES="$LANGUAGES<string>$(basename "$dir" .lproj)</string>"
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Snapline</string>
  <key>CFBundleDisplayName</key><string>Snapline</string>
  <key>CFBundleIdentifier</key><string>app.snapline.Snapline</string>
  <key>CFBundleExecutable</key><string>Snapline</string>
  <key>CFBundleIconFile</key><string>Snapline</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array>${LANGUAGES}</array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key>
  <string>Snapline watches for newly taken screenshots so they can hang on your shelf.</string>
  <key>NSScreenCaptureUsageDescription</key>
  <string>Snapline saves local previews when you capture app windows.</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>Snapline reopens documents and pages in their source apps when you click a card.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - \
  --requirements '=designated => identifier "app.snapline.Snapline"' "$APP" >/dev/null
echo "Built $APP"
