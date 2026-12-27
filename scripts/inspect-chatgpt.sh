#!/bin/bash
# Memeriksa aplikasi ChatGPT untuk macOS versi publik terbaru (unduhan resmi OpenAI):
# skema URL, App Intents, dukungan AppleScript, dan label tombol Voice di bundle.
set -uo pipefail
OUT="$1"; mkdir -p "$OUT"; REPORT="$OUT/chatgpt-inspect.txt"
WORK=$(mktemp -d)
echo "Waktu: $(date -u)" > "$REPORT"
if ! curl -fsSL -o "$WORK/ChatGPT.dmg" https://persistent.oaistatic.com/sidekick/public/ChatGPT.dmg; then
  echo "Unduhan ChatGPT.dmg gagal" >> "$REPORT"; exit 0
fi
MNT="$WORK/mnt"; mkdir -p "$MNT"
hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$WORK/ChatGPT.dmg" >/dev/null
APP=$(find "$MNT" -maxdepth 1 -name "*.app" | head -1)
echo "Aplikasi: $APP" >> "$REPORT"
{
  echo "== Info.plist (kunci penting)"
  for k in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion NSAppleScriptEnabled OSAScriptingDefinition; do
    printf "%s: " "$k"; /usr/libexec/PlistBuddy -c "Print $k" "$APP/Contents/Info.plist" 2>/dev/null || echo "(tidak ada)"
  done
  echo "== CFBundleURLTypes"
  /usr/libexec/PlistBuddy -c "Print CFBundleURLTypes" "$APP/Contents/Info.plist" 2>/dev/null || echo "(tidak ada skema URL)"
  echo "== NSUserActivityTypes"
  /usr/libexec/PlistBuddy -c "Print NSUserActivityTypes" "$APP/Contents/Info.plist" 2>/dev/null || echo "(tidak ada)"
  echo "== App Intents / Shortcuts metadata"
  find "$APP" -name "*.appintents" -maxdepth 6 2>/dev/null | head
  find "$APP" -path "*Metadata.appintents*" -name "extract.actionsdata" 2>/dev/null | while read f; do
    echo "-- $f"; python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print('\n'.join(sorted(d.get('actions',{}).keys())))" "$f" 2>/dev/null | head -50
  done
  echo "== sdef (AppleScript)"
  find "$APP" -name "*.sdef" 2>/dev/null | head
  echo "== String terkait voice di bundle"
  find "$APP" \( -name "*.strings" -o -name "*.xcstrings" -o -name "*.loctable" \) 2>/dev/null | head -20
  (strings -n 6 "$APP/Contents/MacOS/"* 2>/dev/null; find "$APP" \( -name "*.strings" -o -name "*.xcstrings" \) -path "*en*" -exec cat {} + 2>/dev/null) \
    | grep -i -E "voice mode|start voice|end voice|voice conversation|dictat|skydive|keyboard shortcut" | sort -u | head -150
} >> "$REPORT" 2>&1
hdiutil detach "$MNT" >/dev/null 2>&1 || true
cat "$REPORT" | head -250
