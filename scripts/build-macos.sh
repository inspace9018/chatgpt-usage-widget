#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(/usr/bin/plutil -extract version raw -o - "$ROOT/package.json")"
BUILD="$ROOT/build/macos"
APP="$BUILD/ChatGPT Usage Widget.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ROOT/dist"
SOURCES=("$ROOT/macos/Core.swift" "$ROOT/macos/CLIClient.swift" "$ROOT/macos/XReset.swift" "$ROOT/macos/ResetNews.swift" "$ROOT/macos/ResetAlerts.swift" "$ROOT/macos/App.swift")
for ARCH in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -O -target "$ARCH-apple-macosx12.0" -framework AppKit -framework CoreGraphics -framework ServiceManagement "${SOURCES[@]}" -o "$BUILD/widget-$ARCH"
done
lipo -create "$BUILD/widget-arm64" "$BUILD/widget-x86_64" -output "$APP/Contents/MacOS/ChatGPTUsageWidget"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.inspace9018.chatgpt-usage-widget</string>
<key>CFBundleName</key><string>ChatGPT Usage Widget</string>
<key>CFBundleDisplayName</key><string>ChatGPT Usage Widget</string>
<key>CFBundleExecutable</key><string>ChatGPTUsageWidget</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
cp "$ROOT/reset-x.js" "$APP/Contents/Resources/reset-x.js"
cp "$ROOT/README.md" "$APP/Contents/Resources/README.md"
"$APP/Contents/MacOS/ChatGPTUsageWidget" --icon-output "$BUILD/AppIcon.png"
mkdir -p "$BUILD/AppIcon.iconset"
for SIZE in 16 32 128 256 512; do
  sips -z "$SIZE" "$SIZE" "$BUILD/AppIcon.png" --out "$BUILD/AppIcon.iconset/icon_${SIZE}x${SIZE}.png" >/dev/null
  DOUBLE=$((SIZE * 2))
  sips -z "$DOUBLE" "$DOUBLE" "$BUILD/AppIcon.png" --out "$BUILD/AppIcon.iconset/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"
"$APP/Contents/MacOS/ChatGPTUsageWidget" --self-test
"$APP/Contents/MacOS/ChatGPTUsageWidget" --smoke-output "$BUILD/previews"
codesign --verify --deep --strict "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ROOT/dist/ChatGPTUsageWidget-$VERSION-macOS-Universal.zip"
DMG_STAGE="$BUILD/dmg"
mkdir -p "$DMG_STAGE"
ditto "$APP" "$DMG_STAGE/ChatGPT Usage Widget.app"
ln -sfn /Applications "$DMG_STAGE/Applications"
hdiutil create -volname "ChatGPT Usage Widget" -srcfolder "$DMG_STAGE" -ov -format UDZO "$ROOT/dist/ChatGPTUsageWidget-$VERSION-macOS-Universal.dmg"
echo "macOS packages: $ROOT/dist"
