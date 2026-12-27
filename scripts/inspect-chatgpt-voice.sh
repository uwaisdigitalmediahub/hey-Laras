#!/bin/bash
# Pemeriksaan lanjutan aplikasi ChatGPT baru (com.openai.codex): perintah Voice,
# pintasan bawaannya, rute deep link codex://, dan teks tombol berbahasa Inggris.
set -uo pipefail
export LC_ALL=C
OUT="$1"; mkdir -p "$OUT"; R="$OUT/voice.txt"
WORK=$(mktemp -d)
curl -fsSL -o "$WORK/c.dmg" https://persistent.oaistatic.com/codex-app-prod/Codex.dmg || { echo "unduh gagal" > "$R"; exit 0; }
hdiutil attach -nobrowse -readonly -mountpoint "$WORK/m" "$WORK/c.dmg" >/dev/null
APP=$(find "$WORK/m" -maxdepth 1 -name "*.app" | head -1)
npx --yes @electron/asar extract "$APP/Contents/Resources/app.asar" "$WORK/x" >/dev/null 2>&1
X="$WORK/x"
python3 "$(dirname "$0")/inspect_asar.py" "$X" "$R"
echo "Versi: $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")" >> "$R"
ls "$X" >> "$R"; ls "$X/.vite/build" "$X/webview" 2>/dev/null | head -60 >> "$R"
hdiutil detach "$WORK/m" >/dev/null 2>&1 || true
wc -c "$R"
