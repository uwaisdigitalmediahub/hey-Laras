# Instalasi Hey Laras

## Kebutuhan
- Mac dengan Apple Silicon (dioptimalkan untuk Mac mini M4), macOS 14 Sonoma atau lebih baru.
- Aplikasi **ChatGPT untuk macOS** dari OpenAI, sudah login (akun Plus atau lebih tinggi untuk Voice).
- Mikrofon: bawaan, webcam USB, atau mikrofon eksternal.

## Memasang dari DMG (rilis GitHub)
1. Unduh `HeyLaras-vX.Y.Z.dmg` dari halaman Releases repository ini.
2. Buka DMG, seret **Hey Laras** ke **Applications**.
3. Buka pertama kali. Hey Laras belum ditandatangani sertifikat Apple Developer dan belum dinotarisasi, jadi Gatekeeper akan menahannya:
   - **macOS 15 Sequoia atau lebih baru:** klik dua kali Hey Laras → pilih *Selesai* → buka **Pengaturan Sistem > Privasi & Keamanan**, gulir ke bawah, klik **Tetap Buka** (Open Anyway) → konfirmasi.
   - **macOS 14 Sonoma:** klik kanan Hey Laras → **Buka** → **Buka**.
   - Jangan mematikan Gatekeeper atau System Integrity Protection.
4. Ikon Hey Laras muncul di menu bar (kanan atas). Jendela dashboard terbuka saat pertama kali.

## Izin macOS
| Izin | Untuk apa | Tempat |
|---|---|---|
| Mikrofon | Mendengar "Hey Laras" (diproses di memori, tidak disimpan) | Privasi & Keamanan > Mikrofon |
| Pengenalan Ucapan | Mengenali wake word secara lokal (on-device) | Privasi & Keamanan > Pengenalan Ucapan |
| Aksesibilitas | Membuka ChatGPT dan menekan tombol Voice tanpa mouse | Privasi & Keamanan > Aksesibilitas |
| Otomatisasi (opsional) | Notes, pengatur volume (fitur otomatisasi Mac) | Privasi & Keamanan > Otomatisasi |
| Pengingat (opsional) | Membuat pengingat lewat suara | Privasi & Keamanan > Pengingat |

Halaman **Izin macOS** di Hey Laras menampilkan status dan tombol ke pengaturan yang tepat.

> **Setelah update:** karena aplikasi ditandatangani ad-hoc, macOS bisa menganggap versi baru sebagai aplikasi lain. Bila tombol Voice tidak bisa ditekan setelah memasang versi baru, buka Aksesibilitas, hapus Hey Laras (−), lalu tambahkan lagi (+) dari folder Applications.

## Konfigurasi awal (5 menit)
1. **Mikrofon:** halaman *Mikrofon* → pilih perangkat (mis. webcam USB) → *Kalibrasi (3 detik hening)*.
2. **Wake word:** halaman *Wake Word* → pilih Hey Laras / Halo Laras / Hai Laras / custom → *Mode uji* → ucapkan beberapa kali, lihat teks yang terdengar. Tambahkan ejaan alternatif bila perlu.
3. **ChatGPT:** halaman *ChatGPT Voice* → *Test ChatGPT Voice*. Bila tombol tidak ditemukan, buka *Diagnostik > Pindai UI ChatGPT* untuk melihat label tombol, lalu sesuaikan label.
4. **Always On (Mac mini):** halaman *Always On & Pintasan* → nyalakan *Buka saat login* dan *Always On*. Atur layar mati di Pengaturan Sistem > Layar Kunci; Mac tetap tidak tidur.

## AI provider opsional (v1.1)
Tidak wajib. Halaman *AI Provider*:
1. Tempel API key (disimpan di Keychain), centang **Saya mengizinkan Laras memakai API berbayar ini**, tekan *Test koneksi* (gratis, hanya mengambil daftar model), pilih model.
2. Isi harga per 1 juta token dari halaman harga resmi agar perkiraan biaya di *Statistik API* akurat.
3. Ollama (gratis, lokal): pasang Ollama, `ollama pull llama3.2`, pilih model di Hey Laras.
4. Pilih provider aktif, atau ucapkan "Laras, gunakan Gemini". Kembali dengan "Laras, kembali ke ChatGPT".

## OpenClaw (v1.1)
1. Di `~/.openclaw/openclaw.json` aktifkan endpoint OpenAI-compatible, lalu restart gateway:
   ```json5
   { gateway: { http: { endpoints: { chatCompletions: { enabled: true } } } } }
   ```
2. Halaman *OpenClaw* → *Periksa OpenClaw* (mendeteksi CLI, versi, port, mode autentikasi) → tempel token/password gateway → pilih agent → *Kirim ke OpenClaw*.
3. Ucapkan "Laras, jalankan OpenClaw" untuk mode OpenClaw, atau "Laras, OpenClaw rangkum file laporan".

## Build sendiri dari source
Butuh Xcode 15.4+ (disarankan Xcode 16).
```bash
git clone https://github.com/uwaisdigitalmediahub/hey-Laras.git
cd hey-Laras
swift test                 # unit test
./scripts/build-app.sh     # menghasilkan build/Hey Laras.app (arm64, ad-hoc signed)
./scripts/make-dmg.sh      # menghasilkan dist/HeyLaras-vX.Y.Z.dmg
```
Membuka di Xcode: `File > Open` → pilih `Package.swift`, atau buat proyek Xcode dengan XcodeGen:
```bash
brew install xcodegen && xcodegen generate && open HeyLaras.xcodeproj
```

## Menghapus
Keluar dari Hey Laras (menu bar > Keluar), hapus dari Applications. Data lokal ada di `~/Library/Application Support/Hey Laras/`, pengaturan di `~/Library/Preferences/id.uwais.heylaras.plist`, kunci API di Keychain (layanan `id.uwais.heylaras`). Tombol *Hapus seluruh data lokal* di halaman Diagnostik menghapus semuanya sekaligus.
