#!/bin/sh
# 릴리스 빌드 후 build/CursorHalo.app 번들을 만든다 (ad-hoc 서명, 비공증).
#   VERSION=0.1.0  Info.plist 버전 (기본 0.0.1)
#   UNIVERSAL=1    arm64 + x86_64 유니버설 바이너리 (기본: 현재 Mac 아키텍처만)
set -e
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.0.1}"
ARCH_FLAGS=""
[ "${UNIVERSAL:-0}" = 1 ] && ARCH_FLAGS="--arch arm64 --arch x86_64"
# shellcheck disable=SC2086
swift build -c release $ARCH_FLAGS
APP=build/CursorHalo.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp assets/icon/AppIcon.icns "$APP/Contents/Resources/"
# shellcheck disable=SC2086
cp "$(swift build -c release $ARCH_FLAGS --show-bin-path)/CursorHalo" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.trueshine.cursorhalo</string>
  <key>CFBundleName</key><string>Cursor Halo</string>
  <key>CFBundleDisplayName</key><string>Cursor Halo</string>
  <key>CFBundleExecutable</key><string>CursorHalo</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null
# 번들 안에 중첩 코드(프레임워크·헬퍼)가 생기면 --deep 대신 안쪽부터 각각 서명한 뒤 바깥 .app 을 서명한다.
codesign --force --sign - "$APP"
echo "$APP"
