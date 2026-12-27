#!/bin/bash
# Membuat installer DMG dari build/Hey Laras.app
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(cat VERSION)"
APP="build/Hey Laras.app"
OUT="dist/HeyLaras-v${VERSION}.dmg"
STAGE="build/dmg"
mkdir -p dist
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "docs/Cara pasang.txt" "$STAGE/Cara pasang.txt"
rm -f "$OUT"
hdiutil create -volname "Hey Laras ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$OUT"
(cd build && ditto -c -k --keepParent "Hey Laras.app" "../dist/HeyLaras-v${VERSION}-app.zip")
(cd dist && shasum -a 256 "HeyLaras-v${VERSION}.dmg" "HeyLaras-v${VERSION}-app.zip" > SHA256SUMS.txt)
ls -la dist
