#!/bin/bash
# Membuat rekaman uji sintetis dengan suara TTS macOS (say).
# pos_* = harus memicu wake word, neg_* = tidak boleh memicu.
set -euo pipefail
OUT="$1"; mkdir -p "$OUT"
AVAILABLE=$(say -v '?' | awk '{print $1}')
VOICES=()
for v in Samantha Daniel Karen Moira Tessa Alex Fred Victoria Damayanti Rishi Aaron Nicky; do
  if echo "$AVAILABLE" | grep -qx "$v"; then VOICES+=("$v"); fi
done
[ ${#VOICES[@]} -eq 0 ] && VOICES=("$(echo "$AVAILABLE" | head -1)")
echo "Suara: ${VOICES[*]}"
POS=("Hey Laras" "Halo Laras" "Hai Laras" "Hey Laras, buka Skydive" "Hey Laras, gunakan Gemini")
NEG=("Hari ini cuaca cerah sekali" "Lara sedang makan siang" "Hey Lisa, apa kabar" "Halo, apa kabar semuanya" "Jualan kita laris manis" "Tolong ambilkan air minum" "Kemarin aku ketemu teman di pasar" "Hello there, how are you")
RATES=(170 200)
i=0
for v in "${VOICES[@]}"; do
  for r in "${RATES[@]}"; do
    for p in "${POS[@]}"; do
      i=$((i+1)); say -v "$v" -r "$r" -o "$OUT/pos_$(printf %03d $i)_${v}.aiff" "$p"
      echo "pos_$(printf %03d $i)_${v}.aiff|$v|$r|$p" >> "$OUT/manifest.txt"
    done
  done
  for p in "${NEG[@]}"; do
    i=$((i+1)); say -v "$v" -r 185 -o "$OUT/neg_$(printf %03d $i)_${v}.aiff" "$p"
    echo "neg_$(printf %03d $i)_${v}.aiff|$v|185|$p" >> "$OUT/manifest.txt"
  done
  # Batasi jumlah total agar CI tetap cepat.
  [ $i -ge 60 ] && break
done
ls "$OUT" | wc -l
