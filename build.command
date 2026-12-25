#!/bin/bash
# ดับเบิลคลิกเพื่อสร้างและเปิดเกม
set -e
cd "$(dirname "$0")"
if ! xcrun --find clang >/dev/null 2>&1; then
  echo "ต้องติดตั้งเครื่องมือของ Apple ก่อน กดติดตั้งในหน้าต่างที่เด้งขึ้นมา แล้วเปิดไฟล์นี้อีกครั้ง"
  xcode-select --install || true; exit 1
fi
APP=build/ThaasMaew.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun clang -Os -Wall -fobjc-arc -mmacosx-version-min=11.0 src/main.m src/pet.c src/social.c \
  -framework Cocoa -framework IOKit -o "$APP/Contents/MacOS/ThaasMaew"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ทาสแมว</string>
<key>CFBundleIdentifier</key><string>local.thaasmaew</string>
<key>CFBundleExecutable</key><string>ThaasMaew</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>11.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>ให้แมวไปเที่ยวหาและแต่งงานกับแมวของเพื่อนใน LAN เดียวกัน</string>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "เสร็จแล้ว กำลังเปิดเกม (ดูไอคอนอุ้งเท้าบนแถบเมนู)"
open "$APP"
