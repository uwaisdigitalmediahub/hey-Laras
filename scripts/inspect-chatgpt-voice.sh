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
ctx() { find "$X" \( -name '*.js' -o -name '*.mjs' \) -not -path '*/node_modules/*' -print0 | xargs -0 grep -a -h -o -E ".{0,$2}$1.{0,$3}" 2>/dev/null | sort -u | head -${4:-20}; }
{
  echo "Versi: $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
  echo "== composer.startVoiceMode"; ctx 'composer\.startVoiceMode' 200 400
  echo "== sh(realtimeVoice)"; ctx '\.\.\.sh\("realtimeVoice[^"]*"\)' 120 300 30
  echo "== definisi sh / keybinding realtimeVoice"; ctx 'id:"realtimeVoice[^"]*"' 50 350 30
  echo "== New voice chat"; ctx 'New voice chat' 300 300 10
  echo "== Rute deep link (konteks skydive/launch)"; ctx 'codex://launch' 300 300 5; ctx '"skydive"' 150 150 10
  echo "== hostname/pathname di handler URL"; ctx 'open-url' 100 400 10
  echo "== realtime di router URL"; ctx '(case|===)"(voice|realtime|realtime-voice|new-voice|voice-chat)"' 200 200 20
  echo "== File locale"
  find "$X" -name "*.json" \( -path "*en*" -o -name "en*.json" \) -not -path '*/node_modules/*' | head -20
  for f in $(find "$X" -name "*.json" -not -path '*/node_modules/*' | xargs grep -l -i "voice" 2>/dev/null | grep -i -E "/en[-_.]|en-US|/en/" | head -5); do
    echo "-- $f"; grep -a -o -i -E '"[^"]*voice[^"]*"\s*:\s*"[^"]{0,120}"' "$f" | head -80
  done
  echo "== Teks pesan voice (defaultMessage)"; ctx 'defaultMessage:"[^"]{0,60}[Vv]oice[^"]{0,60}"' 80 20 120
  echo "== aria-label voice"; ctx '"aria-label":[^,]{0,80}[Vv]oice' 20 60 40
} > "$R" 2>&1
hdiutil detach "$WORK/m" >/dev/null 2>&1 || true
wc -c "$R"
