#!/usr/bin/env bash
# Package genA into a real .app bundle and ad-hoc sign it for local use.
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"

echo "▸ Building genA ($CONFIG, native SwiftPM)…"
swift build --build-system native -c "$CONFIG"

BIN=".build/$CONFIG/genA"
APP="build/genA.app"

if [ ! -x "$BIN" ]; then
  echo "build produced no executable at $BIN" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/genA"

if [ -f "Resources/icon.icns" ]; then
  cp "Resources/icon.icns" "$APP/Contents/Resources/icon.icns"
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>genA</string>
    <key>CFBundleDisplayName</key>
    <string>genA</string>
    <key>CFBundleIdentifier</key>
    <string>com.gena.player</string>
    <key>CFBundleExecutable</key>
    <string>genA</string>
    <key>CFBundleIconFile</key>
    <string>icon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.music</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>
    <string>MIT licensed. Built with SwiftUI, Metal and MetalFX.</string>
</dict>
</plist>
PLIST

echo "▸ Signing ad-hoc…"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "✓ $APP"
