#!/bin/zsh
# Build SysMon.app (menu bar app) từ Swift Package, không cần Xcode project.
#   ./build.sh            build release
#   ./build.sh --test     chạy test trước rồi mới build
set -euo pipefail
cd "${0:A:h}"

if [[ "${1:-}" == "--test" ]]; then
  swift test
fi

swift build -c release --product SysMon
BIN="$(swift build -c release --show-bin-path)/SysMon"

APP=build/SysMon.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SysMon"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"   # vẽ lại bằng: python3 scripts/make_icon.py

# Ký ad-hoc để chạy được trên Apple Silicon và dùng được "Mở cùng macOS"
codesign --force --sign - "$APP"
touch "$APP"   # để Finder nạp lại icon
echo "Built: $PWD/$APP"
