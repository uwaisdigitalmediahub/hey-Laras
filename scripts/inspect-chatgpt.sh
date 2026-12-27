#!/bin/bash
# Memeriksa aplikasi ChatGPT untuk macOS versi publik terbaru (unduhan resmi OpenAI):
# skema URL, App Intents, dukungan AppleScript, dan label tombol Voice di bundle.
set -uo pipefail
export LC_ALL=C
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
  find "$APP" \( -name "*.strings" -o -name "*.xcstrings" -o -name "*.loctable" \) 2>/dev/null | grep -v "ChatGPTPets" | head -20
  (strings -n 6 "$APP/Contents/MacOS/"* 2>/dev/null; find "$APP" \( -name "*.strings" -o -name "*.xcstrings" \) -path "*en*" -exec cat {} + 2>/dev/null) \
    | grep -a -i -E "voice mode|start voice|end voice|voice conversation|dictat|skydive|keyboard shortcut" | sort -u | head -150
  echo "== Rute URL chatgpt:// di biner"
  find "$APP/Contents" -type f \( -perm -u+x -o -name "*.dylib" \) 2>/dev/null | while read f; do strings -n 8 "$f" 2>/dev/null; done \
    | grep -a -o -E "chatgpt://[A-Za-z0-9_./?=&%-]+" | sort -u | head -60
  echo "== Kata kunci voice di framework"
  find "$APP/Contents/Frameworks" -type f -perm -u+x 2>/dev/null | head -40 | while read f; do strings -n 6 "$f" 2>/dev/null; done \
    | grep -a -i -E "^(start|end|stop|exit) voice|voice mode|voicemode|skydive shortcut" | sort -u | head -80
} >> "$REPORT" 2>&1
# Pasang ke /Applications di mesin CI agar uji otomatisasi bisa membuka aplikasi ChatGPT sungguhan (tanpa login).
# ChatGPT Classic dipasang dengan nama lain, seperti Mac yang sudah memakai ChatGPT baru.
if [ "${CI:-}" = "true" ] && [ -n "$APP" ]; then
  ditto "$APP" "/Applications/ChatGPT Classic.app" && echo "ChatGPT Classic dipasang di /Applications (CI)" >> "$REPORT"
fi
hdiutil detach "$MNT" >/dev/null 2>&1 || true
# Aplikasi ChatGPT baru (gabungan Chat, Work, Codex; bundle id com.openai.codex).
if curl -fsSL -o "$WORK/New.dmg" https://persistent.oaistatic.com/codex-app-prod/Codex.dmg; then
  M2="$WORK/mnt2"; mkdir -p "$M2"
  hdiutil attach -nobrowse -readonly -mountpoint "$M2" "$WORK/New.dmg" >/dev/null
  NEW=$(find "$M2" -maxdepth 1 -name "*.app" | head -1)
  {
    echo "== ChatGPT baru: $NEW"
    for k in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
      printf "%s: " "$k"; /usr/libexec/PlistBuddy -c "Print $k" "$NEW/Contents/Info.plist" 2>/dev/null || echo "(tidak ada)"
    done
    /usr/libexec/PlistBuddy -c "Print CFBundleURLTypes" "$NEW/Contents/Info.plist" 2>/dev/null
  } >> "$REPORT"
  if [ "${CI:-}" = "true" ] && [ -n "$NEW" ]; then
    ditto "$NEW" /Applications/ChatGPT.app && echo "ChatGPT baru dipasang di /Applications (CI)" >> "$REPORT"
  fi
  hdiutil detach "$M2" >/dev/null 2>&1 || true
else
  echo "Unduhan ChatGPT baru gagal" >> "$REPORT"
fi
cat "$REPORT" | head -250
