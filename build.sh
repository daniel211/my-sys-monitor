#!/bin/zsh
# Build SysMon.app (menu bar app) bằng swiftc, không cần Xcode project.
set -euo pipefail
cd "${0:A:h}"

APP=build/SysMon.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/"   # vẽ lại bằng: python3 make_icon.py

swiftc -O -parse-as-library -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  Sources/main.swift -o "$APP/Contents/MacOS/SysMon"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.sysmon.menubar</string>
  <key>CFBundleName</key><string>SysMon</string>
  <key>CFBundleExecutable</key><string>SysMon</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

# Ký ad-hoc để chạy được trên Apple Silicon và dùng được "Mở cùng macOS"
codesign --force --sign - "$APP"
touch "$APP"   # để Finder nạp lại icon
echo "Built: $PWD/$APP"
