#!/bin/sh
# 릴리스 빌드 후 build/CursorHalo.app 번들을 만든다 (ad-hoc 서명, 비공증).
set -e
cd "$(dirname "$0")/.."
swift build -c release
APP=build/CursorHalo.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/CursorHalo" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.trueshine.cursorhalo</string>
  <key>CFBundleName</key><string>Cursor Halo</string>
  <key>CFBundleExecutable</key><string>CursorHalo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "$APP"
