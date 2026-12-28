#!/bin/bash
# Uji di GitHub Actions (macOS). Hasil ditulis ke folder ci/.
set -uo pipefail
cd "$(dirname "$0")/.."
APP="build/Hey Laras.app"
BIN="$APP/Contents/MacOS/HeyLaras"
CI_DIR="ci"; mkdir -p "$CI_DIR"

echo "== 1. Jalankan normal (mode aman) 25 detik, ukur CPU & RAM"
open -n "$APP" --args --safe-mode
sleep 25
PID=$(pgrep -n HeyLaras || true)
if [ -n "$PID" ]; then
  ps -o pid,%cpu,rss,etime,command -p "$PID" | tee "$CI_DIR/idle-usage.txt"
  top -l 3 -s 2 -pid "$PID" -stats pid,cpu,mem | tail -2 >> "$CI_DIR/idle-usage.txt"
  kill "$PID"; sleep 2
else
  echo "Aplikasi tidak berjalan (crash?)" | tee "$CI_DIR/idle-usage.txt"
fi

echo "== 2a. Mendengarkan, jendela tertutup (standby sungguhan) 40 detik"
defaults write id.uwais.heylaras heylaras.settings.v1 -data "$(printf '{"onboardingDone":true}' | xxd -p | tr -d '\n')"
open -n "$APP" --args --report-after 35 "$PWD/$CI_DIR/standby-report.txt"
sleep 15
PID=$(pgrep -n HeyLaras || true)
if [ -n "$PID" ]; then
  top -l 6 -s 4 -pid "$PID" -stats pid,cpu,mem | grep -E "^ *$PID" | tee "$CI_DIR/standby-usage.txt"
  ps -o pid,%cpu,rss,etime,time -p "$PID" | tee -a "$CI_DIR/standby-usage.txt"
  sleep 4; kill "$PID"; sleep 2
fi
defaults delete id.uwais.heylaras heylaras.settings.v1 2>/dev/null || true

echo "== 2. Jalankan normal (mendengarkan, dashboard terbuka) 25 detik"
open -n "$APP" --args --report-after 22 "$PWD/$CI_DIR/listening-report.txt"
sleep 25
PID=$(pgrep -n HeyLaras || true)
if [ -n "$PID" ]; then
  ps -o pid,%cpu,rss,etime,command -p "$PID" | tee "$CI_DIR/listening-usage.txt"
  top -l 3 -s 2 -pid "$PID" -stats pid,cpu,mem | tail -2 >> "$CI_DIR/listening-usage.txt"
  kill "$PID"; sleep 2
else
  echo "Aplikasi tidak berjalan (crash?)" | tee "$CI_DIR/listening-usage.txt"
fi
system_profiler SPAudioDataType > "$CI_DIR/audio-devices.txt" 2>&1 || true

echo "== 3. Tur layar"
rm -rf "$CI_DIR/screens"
open -W -n "$APP" --args --tour "$PWD/$CI_DIR/screens"
cat "$CI_DIR/screens/tour.txt" || echo "Tur gagal"

echo "== 4. Uji otomatisasi tombol Voice terhadap aplikasi tiruan"
MOCK="build/MockChatGPT.app"
rm -rf "$MOCK"; cp -R "$APP" "$MOCK"
/usr/libexec/PlistBuddy -c "Set CFBundleIdentifier id.uwais.heylaras.mockchatgpt" "$MOCK/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleName MockChatGPT" "$MOCK/Contents/Info.plist"
codesign --force --sign - "$MOCK"
rm -f "${TMPDIR:-/tmp}/mockchatgpt.log"
open -n "$MOCK" --args --mock-chatgpt
sleep 4
open -W -n "$APP" --args --ax-selftest id.uwais.heylaras.mockchatgpt "$PWD/$CI_DIR/ax-selftest.json" --no-deeplink
python3 -c "import json;d=json.load(open('$CI_DIR/ax-selftest.json'));print({k:v for k,v in d.items() if k!='scan'})" || echo "ax-selftest tidak menghasilkan file"
echo "-- dengan deep link (metode A, aplikasi tiruan menangani chatgpt://)"
open -W -n "$APP" --args --ax-selftest id.uwais.heylaras.mockchatgpt "$PWD/$CI_DIR/ax-selftest-deeplink.json"
python3 -c "import json;d=json.load(open('$CI_DIR/ax-selftest-deeplink.json'));print({k:v for k,v in d.items() if k!='scan'})" || true
pkill -f "MockChatGPT.app" || true
sleep 1
echo "-- tiruan ChatGPT baru (tanpa tombol Voice; Voice lewat Control+Shift+V)"
open -n "$MOCK" --args --mock-chatgpt --mock-unified
sleep 4
open -W -n "$APP" --args --ax-selftest id.uwais.heylaras.mockchatgpt "$PWD/$CI_DIR/ax-selftest-unified.json" --unified
python3 -c "import json;d=json.load(open('$CI_DIR/ax-selftest-unified.json'));print({k:v for k,v in d.items() if k!='scan'})" || true
echo "-- tiruan ChatGPT baru saat aplikasi lain (TextEdit) di depan"
pkill -f "MockChatGPT.app" || true; sleep 1
open -n "$MOCK" --args --mock-chatgpt --mock-unified
sleep 4
open -W -n "$APP" --args --ax-selftest id.uwais.heylaras.mockchatgpt "$PWD/$CI_DIR/ax-selftest-unified-bg.json" --unified --background
python3 -c "import json;d=json.load(open('$CI_DIR/ax-selftest-unified-bg.json'));print({k:v for k,v in d.items() if k!='scan'})" || true
pkill -x TextEdit || true
cat "${TMPDIR:-/tmp}/mockchatgpt.log" > "$CI_DIR/mockchatgpt.log" 2>/dev/null || true
pkill -f "MockChatGPT.app" || true

echo "== 4b. Uji otomatisasi terhadap ChatGPT Desktop asli (belum login)"
ls -d /Applications/ChatGPT*.app 2>/dev/null || echo "ChatGPT tidak terpasang di CI"
echo "-- pilihan Otomatis (harus memilih ChatGPT baru)"
open -W -n "$APP" --args --ax-selftest auto "$PWD/$CI_DIR/ax-chatgpt-auto.json" --auto
python3 -c "import json;d=json.load(open('$CI_DIR/ax-chatgpt-auto.json'));print({k:v for k,v in d.items() if k!='scan'})" || true
pkill -f "/Applications/ChatGPT.app/" || true
sleep 2
echo "-- ChatGPT Classic"
if [ -d "/Applications/ChatGPT Classic.app" ]; then
  open -W -n "$APP" --args --ax-selftest com.openai.chat "$PWD/$CI_DIR/ax-chatgpt.json"
  python3 -c "import json;d=json.load(open('$CI_DIR/ax-chatgpt.json'));print({k:v for k,v in d.items() if k!='scan'})" || true
  pkill -f "ChatGPT Classic.app" || true
fi

if [ "${FULL_TESTS:-false}" != "true" ]; then echo "== 5. (dilewati: uji wake word penuh hanya saat full_tests)"; echo "== selesai"; exit 0; fi
echo "== 5. Uji wake word dengan audio sintetis"
scripts/generate-test-audio.sh build/test-audio > "$CI_DIR/test-audio.txt" 2>&1
cp build/test-audio/manifest.txt "$CI_DIR/test-audio-manifest.txt" 2>/dev/null || true
open -W -n "$APP" --env LARAS_TEST_CONFIGS=en-US:lm,en-US:nolm,en-ID:lm,id-ID:lm --args --selftest-wake "$PWD/build/test-audio" "$PWD/$CI_DIR/wake-selftest.json"
python3 - "$CI_DIR/wake-selftest.json" <<'PY' || true
import json,sys
d=json.load(open(sys.argv[1]))
print("izin pengenalan ucapan:", d.get("speechPermission"), d.get("authRequest"))
print("bahasa lokal:", ", ".join(d.get("onDeviceLocales",[])))
for l in d.get("locales",[]):
    print(l.get("config"), "lokal" if l.get("onDevice") else "tidak lokal", "LM" if l.get("languageModel") else "", l.get("summary"), "dilewati" if l.get("skipped") else "")
PY
echo "== selesai"
