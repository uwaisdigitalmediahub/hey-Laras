# Laporan Pengujian Hey Laras

Laporan ini jujur: yang tertulis "lulus" benar-benar dijalankan. Yang belum bisa diuji ditandai jelas.




## v1.1.3 (28 Desember 2026, GitHub Actions macos-15)
- 64 uji unit lolos.
- Uji baru "aplikasi lain di depan": TextEdit di depan dan Hey Laras di latar (tidak aktif). Tiruan ChatGPT baru dibawa ke depan, pintasan Control+Shift+V terkirim ke tiruan itu, Voice terverifikasi (11 dtk, termasuk 8 dtk mencari tombol yang memang tidak ada di tiruan), panggilan kedua `alreadyActive`.
- Tiruan ChatGPT Classic: tombol Voice 1,8 dtk. ChatGPT baru asli (belum login): terbuka dan dibawa ke depan, hasil jujur `pressedUnverified`.
- Belum diuji: Stage Manager dan ChatGPT yang sudah login di Mac mini pengguna.

## v1.1.2 (27 Desember 2026, GitHub Actions macos-15, run 24)
- 64 uji unit lolos, termasuk uji baru: kebisingan tetap -40 dBFS tidak lagi membuat status bicara macet, ucapan sesudahnya tetap terdeteksi; "Heylaras" tersambung dikenali.
- Uji wake word dengan 45 rekaman positif dan 30 negatif (suara sintetis): en-US + model khusus 38/45 terdeteksi, 0/30 salah aktif, median 1,26 dtk (sama dengan v1.0). en-US tanpa model 33/45 (sebelumnya 31/45). en-ID 34/45. id-ID tidak tersedia lokal di Mac virtual.
- Tiruan ChatGPT baru: Voice lewat Control+Shift+V terverifikasi. Standby: 0,0–0,2% CPU.
- Belum diuji: ruangan bising sungguhan, mikrofon webcam 1200W Camera, dan Mac mini pengguna.

## v1.1.1 (27 Desember 2026, GitHub Actions macos-15, run 20)
- 61 uji unit lolos (4 baru untuk pemilihan aplikasi ChatGPT).
- Mac virtual dipasangi ChatGPT baru 26.1218.51550 (`com.openai.codex`, /Applications/ChatGPT.app) dan ChatGPT Classic 1.2026.183 (`com.openai.chat`). Pilihan Otomatis memilih ChatGPT baru: lulus.
- ChatGPT baru asli (belum login): aplikasi terbuka, pohon aksesibilitas Electron terbaca (AXWebArea, 7 tombol), pintasan Control+Shift+V terkirim. Hasil jujur: `pressedUnverified`, karena tanpa login tidak ada percakapan Voice.
- Aplikasi tiruan "ChatGPT baru" (Voice hanya lewat Control+Shift+V, tanda aktif "End call"): Voice terverifikasi 6,1 dtk, panggilan kedua `alreadyActive`, akhiri berhasil.
- Aplikasi tiruan Classic: tombol Voice dan deep link tetap lulus.
- Belum diuji: ChatGPT baru yang sudah login, label tombol Voice aslinya, dan Mac mini pengguna.

## Lingkungan
- **GitHub Actions** `macos-15` (Apple Silicon, macOS 15.8.3), Xcode 16.4, Swift 6.1.2 (mode bahasa Swift 5).
- Mesin CI tidak punya mikrofon fisik, speaker, layar fisik, atau akun ChatGPT. Izin Mikrofon, Pengenalan Ucapan, dan Aksesibilitas diberikan ke aplikasi uji dengan mengubah database TCC **di mesin virtual CI sekali pakai** (`scripts/ci-grant-tcc.sh`), lalu Dikte macOS dinyalakan. Ini tidak dilakukan di Mac pengguna.
- **Belum diuji di Mac mini M4 milik pengguna**, dengan mikrofon webcam USB sungguhan, atau dengan akun ChatGPT yang login.

## Hasil v1.1.0 (run CI #13, 27 Desember 2026)
- **Unit test:** 57 lulus, termasuk klien AI dengan server tiruan (format permintaan DeepSeek/OpenAI-compatible, Gemini `generateContent` + `systemInstruction` + pemakaian token, Ollama tanpa kunci, OpenClaw dengan header agent dan sesi `user`, penolakan API berbayar tanpa persetujuan, pesan error HTTP yang terbaca), database lokal (memori, skill, riwayat, statistik, workflow, hapus semua), impor/ekspor JSON & Markdown, parser workflow, kebijakan konfirmasi, petunjuk konfigurasi OpenClaw (JSON5).
- **Tur layar:** 16 halaman + mode gelap tanpa crash.
- **Otomatisasi ChatGPT (aplikasi tiruan):** tombol Voice 1,81 dtk, deep link 0,88 dtk, tanpa percakapan ganda; ChatGPT asli belum login → gagal dengan alasan jujur.
- **Standby, jendela tertutup:** 0,9% CPU, 28 MB RAM.
- **Belum diuji:** panggilan ke Gemini/DeepSeek/OpenAI dengan API key sungguhan, Ollama dan OpenClaw di Mac pengguna, percakapan suara internal dengan mikrofon dan speaker sungguhan, pengingat/Notes/Shortcuts (butuh izin di Mac pengguna).

## Hasil v1.0.0 (run CI #7 dan #8, 27 Desember 2026)

### Unit test
41 test (`swift test`) lulus pada v1.0.0: pencocok wake word (variasi ejaan, penolakan kalimat biasa, custom wake word, sensitivitas), VAD, penyangga cincin, state machine, pengurai perintah Indonesia/Inggris, pintasan keyboard, penggabungan pengaturan lama, pola label tombol, penyamaran API key di log.

### Build
- `scripts/build-app.sh`: `Hey Laras.app` arm64, ditandatangani ad-hoc. ✅
- Proyek Xcode dari `project.yml` (XcodeGen) → `xcodebuild` **BUILD SUCCEEDED**. ✅
- DMG + ZIP + SHA256SUMS dibuat. ✅

### ChatGPT Desktop Voice (fitur utama)
| Uji | Hasil |
|---|---|
| Pemeriksaan ChatGPT untuk macOS versi publik terbaru (1.2026.183) | Bundle `com.openai.chat`. Skema URL terdaftar: `chatgpt`, `openai`, `com.openai.chat`. Tidak ada App Intents, AppleScript, atau pintasan Voice. Biner memuat rute `chatgpt://new-voice-conversation`, `chatgpt://end-voice-conversation`, `chatgpt://pause-voice-conversation`, `chatgpt://new-conversation` (belum didokumentasikan OpenAI). |
| Metode B (Aksesibilitas) pada aplikasi tiruan dengan tombol "Dictate" dan "Start voice mode" | ✅ Tombol Voice yang ditekan (bukan Dikte), status **terverifikasi** dalam 1,75 dtk. |
| Metode A (deep link) pada aplikasi tiruan yang menangani `chatgpt://new-voice-conversation` | ✅ Terverifikasi dalam 0,86 dtk. |
| Pencegahan percakapan ganda (panggilan kedua saat Voice aktif) | ✅ `alreadyActive`, tidak membuka percakapan kedua. |
| Mengakhiri Voice lalu deteksi status tidak aktif | ✅ |
| ChatGPT Desktop asli, **belum login** (di CI) | ChatGPT dibuka, jendela terdeteksi, deep link dicoba, lalu Laras melapor jujur "Tombol Voice Conversation tidak ditemukan" (layar login). Tidak ada laporan berhasil palsu. ⚠️ Perilaku dengan akun login **belum diuji**. |

### Wake word (audio sintetis TTS macOS, melewati jalur deteksi yang sama dengan mikrofon)
75 rekaman: 45 positif (5 suara: Damayanti [Indonesia], Samantha, Daniel, Karen, Moira; 2 kecepatan), 30 negatif. Sensitivitas 0,5, frasa aktif Hey/Halo/Hai Laras.

| Konfigurasi | Terdeteksi (positif) | Salah aktif (negatif) | Median waktu setelah ucapan selesai |
|---|---|---|---|
| en-US + model bahasa khusus "Laras" (bawaan bila id-ID tidak tersedia lokal) | **38/45 (84%)** | **0/30** | 1,29 dtk |
| en-US tanpa model khusus | 31/45 (69%) | 0/30 | 1,31 dtk |
| en-ID (model khusus tidak didukung macOS untuk en-ID) | 35/45 (78%) | 0/30 | 1,32 dtk |
| id-ID | tidak diuji: tidak tersedia lokal di mesin CI | – | – |

Rincian en-US + model khusus: Hey Laras 9/10, Halo Laras 6/10, Hai Laras 9/10, "Hey Laras, buka Skydive" 9/10, "Hey Laras, gunakan Gemini" 5/5. Per suara: Damayanti 9/9, Daniel 9/9, Samantha 8/9, Karen 8/9, Moira (aksen Irlandia) 4/9 (sering terbaca "Hey Siri"). "Halo Laras" kadang terbaca "Hello"/"Halo" saja.

> Ini **bukan** 30 kali uji dengan suara manusia di ruangan. Itu hanya bisa dilakukan di Mac pengguna (lihat "Uji di Mac mini" di bawah). Suara sintetis lebih bersih daripada ruangan nyata, tetapi aksennya juga lebih kaku.

### Sumber daya (CI, Apple Silicon)
| Kondisi | CPU | RAM (phys_footprint) |
|---|---|---|
| Standby mendengarkan, jendela tertutup (40 dtk) | 0,7–1,1% satu inti | 26 MB |
| Mode aman tanpa mikrofon | 0,0–0,2% | 37 MB |
| Dashboard terbuka saat mendengarkan | ±4% | 41 MB |
| Token API saat standby | 0 | – |

Mikrofon CI adalah perangkat virtual (sunyi), jadi pengenal ucapan jarang berjalan. Di ruangan berisik CPU akan lebih tinggi saat ada suara.

### Antarmuka
Tur otomatis membuka dan memotret semua halaman (terang dan gelap) tanpa crash.

## Belum bisa diuji (butuh Mac pengguna)
- Mikrofon webcam USB / eksternal sungguhan, kalibrasi ruangan, 30× "Hey Laras" dengan suara sendiri, false activation dari TV/obrolan.
- ChatGPT Desktop yang login: apakah `chatgpt://new-voice-conversation` langsung menyalakan Voice, dan label asli tombol Voice/akhiri Voice (bawaan sudah memuat beberapa variasi Inggris/Indonesia, bisa diatur di aplikasi).
- Skydive (butuh akun Pro/Business Premium).
- Monitor mati, Mac terkunci, bangun dari tidur, mikrofon dicabut, internet putus: logikanya ada dan tercatat di log, tetapi belum dijalankan pada perangkat fisik.
- Waktu nyata dari ucapan sampai ChatGPT Voice siap.

## Uji di Mac mini (panduan singkat)
1. Pasang, beri izin, pastikan Dikte menyala (Pengaturan Sistem > Keyboard > Dikte).
2. *Wake Word > Mode uji*: ucapkan "Hey Laras" 30 kali dari jarak biasa → lihat jumlah "Terdeteksi". Lalu bicara biasa 5 menit → hitung salah aktif.
3. *Dashboard > Test ChatGPT Voice* 10 kali (ChatGPT tertutup dan terbuka). Catat "Wake word → Voice" di kartu Status.
4. *Diagnostik > Buat laporan* → kirim ke pengembang bila ada masalah.
