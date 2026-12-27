#!/bin/bash
# Build Hey Laras.app (Apple Silicon, arm64) dari Swift Package.
# Pakai di Mac (Xcode 15.4+ / Swift 5.10+):  ./scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(cat VERSION)"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
APP="build/Hey Laras.app"
mkdir -p build

echo "== swift build (release, arm64)"
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

echo "== ikon"
if [ ! -f build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/icon-1024.png
  ICONSET=build/AppIcon.iconset
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s*2)); sips -z $d $d build/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi

echo "== bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/HeyLaras" "$APP/Contents/MacOS/HeyLaras"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Hey Laras</string>
  <key>CFBundleDisplayName</key><string>Hey Laras</string>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID:-id.uwais.heylaras}</string>
  <key>CFBundleExecutable</key><string>HeyLaras</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>CFBundleDevelopmentRegion</key><string>id</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Hey Laras mendengarkan wake word "Hey Laras" secara lokal di Mac ini. Audio tidak disimpan dan tidak dikirim sebelum Anda memanggil.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Hey Laras memakai pengenalan ucapan Apple dalam mode lokal (on-device) untuk mengenali wake word dan perintah suara.</string>
  <key>NSAppleEventsUsageDescription</key><string>Hey Laras mengendalikan aplikasi lain (mis. Notes, Shortcuts, pengatur volume) hanya saat Anda memberi perintah suara.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>Hey Laras membuat pengingat saat Anda memintanya.</string>
  <key>NSRemindersUsageDescription</key><string>Hey Laras membuat pengingat saat Anda memintanya.</string>
  <key>NSHumanReadableCopyright</key><string>© 2026 Uwais Digital Mediahub</string>
</dict>
</plist>
PLIST

echo "== tanda tangan ad-hoc (tanpa sertifikat Apple Developer)"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --verbose=2 "$APP" || true
echo "Selesai: $APP"
