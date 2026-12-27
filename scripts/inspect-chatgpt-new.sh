#!/bin/bash
# Memeriksa aplikasi ChatGPT desktop baru (gabungan Chat, Work, Codex; berbasis Electron)
# dan ChatGPT Classic dari unduhan resmi OpenAI: bundle id, skema URL, rute deep link,
# pintasan keyboard, dan label tombol Voice. Hanya membaca isi aplikasi.
set -uo pipefail
export LC_ALL=C
OUT="$1"; mkdir -p "$OUT"
WORK=$(mktemp -d)
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
{
  echo "Waktu: $(date -u)"
  echo "== Link .dmg di halaman unduhan"
  curl -fsSL -A "$UA" https://chatgpt.com/download/ 2>&1 | grep -o -E 'https://[A-Za-z0-9./_-]+\.dmg' | sort -u
} > "$OUT/download-page.txt" 2>&1
URLS="https://persistent.oaistatic.com/codex-app-prod/Codex.dmg https://persistent.oaistatic.com/sidekick/public/ChatGPT.dmg $(grep -o -E 'https://[^ ]+\.dmg' "$OUT/download-page.txt" | sort -u | tr '\n' ' ')"
i=0
for U in $URLS; do
  i=$((i+1)); R="$OUT/app-$i.txt"; D="$WORK/a$i.dmg"
  echo "URL: $U" > "$R"
  curl -fsSL -o "$D" "$U" || { echo "unduhan gagal" >> "$R"; continue; }
  M="$WORK/m$i"; mkdir -p "$M"
  hdiutil attach -nobrowse -readonly -mountpoint "$M" "$D" >/dev/null || { echo "attach gagal" >> "$R"; continue; }
  APP=$(find "$M" -maxdepth 1 -name "*.app" | head -1)
  {
    echo "Aplikasi: $APP"
    for k in CFBundleIdentifier CFBundleName CFBundleDisplayName CFBundleShortVersionString CFBundleVersion LSMinimumSystemVersion NSMicrophoneUsageDescription; do
      printf "%s: " "$k"; /usr/libexec/PlistBuddy -c "Print $k" "$APP/Contents/Info.plist" 2>/dev/null || echo "(tidak ada)"
    done
    echo "== CFBundleURLTypes"; /usr/libexec/PlistBuddy -c "Print CFBundleURLTypes" "$APP/Contents/Info.plist" 2>/dev/null || echo "(tidak ada)"
    echo "== Frameworks"; ls "$APP/Contents/Frameworks" 2>/dev/null | head -30
    echo "== Resources (atas)"; ls "$APP/Contents/Resources" 2>/dev/null | head -40
    ASAR=$(find "$APP/Contents/Resources" -maxdepth 1 -name "app.asar" | head -1)
    if [ -n "$ASAR" ]; then
      echo "== app.asar ditemukan ($(du -h "$ASAR" | cut -f1))"
      X="$WORK/x$i"; npx --yes @electron/asar extract "$ASAR" "$X" >/dev/null 2>&1 || echo "ekstrak gagal"
      echo "-- package.json"; cat "$X/package.json" 2>/dev/null | head -40
      echo "-- jumlah file js: $(find "$X" -name '*.js' | wc -l)"
      JS=$(find "$X" \( -name '*.js' -o -name '*.mjs' -o -name '*.cjs' -o -name '*.json' \) -not -path '*/node_modules/*' 2>/dev/null)
      echo "-- skema/protokol"
      echo "$JS" | xargs grep -a -h -o -E "setAsDefaultProtocolClient\([^)]{0,60}\)|(chatgpt|codex|openai)://[A-Za-z0-9_./?=&%:-]{1,80}" 2>/dev/null | sort | uniq -c | sort -rn | head -80
      echo "-- kata voice (konteks pendek)"
      echo "$JS" | xargs grep -a -h -o -i -E ".{0,60}(voice[-_ ]?mode|start[-_ ]?voice|end[-_ ]?voice|voice[-_ ]?conversation|newVoice|new-voice|voice-conversation|toggleVoice|toggle-voice|realtime[-_ ]?voice).{0,60}" 2>/dev/null | sort -u | head -150
      echo "-- accelerator"
      echo "$JS" | xargs grep -a -h -o -E "accelerator:\s*\"[^\"]{1,40}\"|registerGlobalShortcut|globalShortcut\.register\([^)]{0,60}" 2>/dev/null | sort | uniq -c | sort -rn | head -60
      echo "-- aria-label terkait voice/suara"
      echo "$JS" | xargs grep -a -h -o -i -E "aria-label[\"']?\s*[:=]\s*[\"'][^\"']{0,40}(voice|suara|dictat|mic)[^\"']{0,40}[\"']" 2>/dev/null | sort -u | head -80
      echo "-- string UI berisi Voice"
      echo "$JS" | xargs grep -a -h -o -E "\"[A-Z][a-z]+( [a-z]+){0,3} voice( [a-z]+){0,3}\"|\"Voice( [a-z]+){0,4}\"" 2>/dev/null | sort | uniq -c | sort -rn | head -80
      find "$X" -name "*.json" -path "*locale*" 2>/dev/null | head -5
    fi
    echo "== String biner utama (voice/url)"
    strings -n 8 "$APP/Contents/MacOS/"* 2>/dev/null | grep -a -i -E "voice|://" | sort -u | head -40
  } >> "$R" 2>&1
  hdiutil detach "$M" >/dev/null 2>&1 || true
done
ls -la "$OUT"
