#!/bin/bash
# HANYA untuk mesin virtual GitHub Actions sekali pakai: memberi izin Mikrofon,
# Pengenalan Ucapan, dan Aksesibilitas ke aplikasi uji tanpa dialog, agar uji
# otomatis bisa berjalan. Jangan jalankan di Mac pribadi.
set -uo pipefail
APP="$1"
[ "${CI:-}" = "true" ] || { echo "Bukan CI, dilewati"; exit 0; }
BID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Contents/Info.plist")
REQ=$(codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => //p')
echo "Bundle: $BID"; echo "Requirement: $REQ"
echo "$REQ" | csreq -r- -b /tmp/laras-csreq.bin && HEX=$(xxd -p /tmp/laras-csreq.bin | tr -d '\n') || HEX=""
NOW=$(date +%s)
CSREQ="NULL"; [ -n "$HEX" ] && CSREQ="X'$HEX'"
grant() {
  local db="$1" svc="$2" sudo_cmd="$3"
  $sudo_cmd sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq, policy_id, indirect_object_identifier_type, indirect_object_identifier, indirect_object_code_identity, flags, last_modified) VALUES ('$svc','$BID',0,2,4,1,$CSREQ,NULL,0,'UNUSED',NULL,0,$NOW);" \
    && echo "OK $svc -> $db" || echo "GAGAL $svc -> $db"
}
USERDB="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
SYSDB="/Library/Application Support/com.apple.TCC/TCC.db"
csrutil status || true
for svc in kTCCServiceMicrophone kTCCServiceSpeechRecognition; do grant "$USERDB" "$svc" ""; grant "$SYSDB" "$svc" "sudo"; done
grant "$SYSDB" kTCCServiceAccessibility "sudo"
grant "$USERDB" kTCCServiceAccessibility ""
sudo sqlite3 "$SYSDB" "select service, client, auth_value from access where client='$BID';" || true
sqlite3 "$USERDB" "select service, client, auth_value from access where client='$BID';" || true

# Pengenal ucapan Apple menolak bekerja (kLSRErrorDomain 201) bila Siri dan Dikte mati.
defaults write com.apple.assistant.support "Dictation Enabled" -bool true || true
defaults write com.apple.HIToolbox AppleDictationAutoEnable -int 1 || true
defaults read com.apple.assistant.support "Dictation Enabled" || true
