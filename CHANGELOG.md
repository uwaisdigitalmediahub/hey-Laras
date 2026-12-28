# Changelog

## 1.1.3 — 28 Desember 2026
Perbaikan: "Hey Laras" terdeteksi, tetapi Voice tidak menyala saat aplikasi lain sedang dipakai.
- Penyebab: sejak macOS 14, aplikasi latar seperti Hey Laras tidak selalu boleh membawa aplikasi lain ke depan. ChatGPT tetap di belakang (atau di strip Stage Manager), tombol Voice tidak ditemukan dalam 3 detik, lalu pintasan Control+Shift+V terkirim ke aplikasi yang sedang di depan.
- Laras kini membawa ChatGPT ke depan dengan beberapa cara (activate, Aksesibilitas AXFrontmost dan AXRaise jendela, membuka ulang aplikasi) dan menunggu sampai ChatGPT benar-benar di depan.
- Tombol Voice dicari sampai 8 detik (sebelumnya 3), dengan pohon aksesibilitas Electron diminta ulang selama pencarian. Label "New voice chat" dari ChatGPT 26.1218 sudah dikenali.
- Pintasan Voice hanya dikirim bila ChatGPT di depan, sehingga tidak lagi masuk ke aplikasi lain. Bila pintasan tidak terbukti, tombol Voice dicari sekali lagi.

## 1.1.2 — 27 Desember 2026
Perbaikan: panggilan "Hey Laras" tidak memicu apa pun, padahal tombol Test ChatGPT Voice berhasil.
- Penyebab: deteksi suara (VAD) hanya menyesuaikan lantai kebisingan saat ruangan sunyi. Di ruangan yang terus bising (kipas, AC, TV, mikrofon webcam dengan gain tinggi) Laras menganggap "sedang ada yang bicara" terus-menerus. Setelah sesi pengenalan pertama ditutup (7 detik), sesi baru tidak pernah dibuka lagi, jadi "Hey Laras" tidak pernah sampai ke pengenal ucapan.
- VAD kini memperkirakan kebisingan latar dari persentil ke-20 tingkat suara 5 detik terakhir (juga saat status bicara) dan mengakhiri status bicara yang tidak berhenti 8 detik.
- Bila suara masih berlangsung setelah sesi ditutup, Laras membuka sesi pengenalan baru.
- Wake word yang ditulis tersambung oleh pengenal ucapan ("Heylaras", "Hailaras") kini dikenali.
- Diagnostik menampilkan jumlah sesi pengenalan, lantai kebisingan, ambang, dan status bicara. Log mencatat sesi yang selesai tanpa wake word (hanya jumlah kata, bukan isinya).
- Model bahasa khusus "Laras" tidak bisa dibuat untuk id-ID di macOS dan sebelumnya dicoba ulang setiap kali mikrofon dibuka. Kegagalan kini diingat, dan bila pilihan bahasa otomatis aktif, wake word memakai en-US dengan model khusus (paling akurat di uji audio sintetis, termasuk suara Indonesia).
- Mikrofon yang dipilih manual (mis. webcam USB) bisa memicu "konfigurasi audio berubah" setiap kali dibuka, sehingga Laras menyalakan ulang mikrofon tiap detik. Laras kini mengabaikan pemberitahuan bila mesin audio masih berjalan, memberi jeda lebih panjang pada perubahan beruntun, dan setelah 4 kali dalam 20 detik memakai mikrofon default sistem.

## 1.1.1 — 27 Desember 2026
Perbaikan: ChatGPT Desktop "Tidak ditemukan" di Mac yang memakai aplikasi ChatGPT baru.
- Sejak Juli 2026 aplikasi ChatGPT untuk Mac adalah aplikasi baru (gabungan Chat, Work, dan Codex) dengan bundle id `com.openai.codex`. Versi 1.1.0 hanya mencari aplikasi lama (`com.openai.chat`, kini ChatGPT Classic), jadi aplikasi baru tidak terdeteksi.
- Laras kini mencari keduanya lewat Launch Services dan folder Applications (termasuk ~/Applications dan Setapp), mengabaikan salinan di Tempat Sampah atau DMG, dan secara bawaan mengutamakan ChatGPT baru. Pilihan Aplikasi (Otomatis / ChatGPT baru / Classic / bundle id lain) ada di halaman ChatGPT Voice.
- ChatGPT baru: Laras membuka pohon aksesibilitas Electron, mencari tombol Voice, lalu memakai pintasan bawaan ChatGPT "Start voice mode" (Control + Shift + V, dibaca dari aplikasi versi 26.1218) dan memverifikasi hasilnya. Aplikasi baru tidak punya deep link Voice.
- ChatGPT Classic tetap memakai deep link `chatgpt://new-voice-conversation` dan tombol Voice.
- Halaman ChatGPT Voice dan Diagnostik menampilkan jenis aplikasi, bundle id, semua salinan yang ditemukan, dan lokasi yang diperiksa bila tidak ditemukan.

## 1.1.0 — 27 Desember 2026
Tahap 6–8.
- **AI provider opsional:** Google Gemini, DeepSeek, OpenAI API, Ollama lokal, gateway OpenClaw lokal. API key di Keychain, base URL, model (ambil daftar model dari kunci), temperature, max tokens, timeout, uji koneksi gratis (daftar model), pencatatan token dan perkiraan biaya. API berbayar hanya dipakai setelah persetujuan eksplisit. Bawaan tetap ChatGPT Desktop Voice.
- **Percakapan suara internal:** speech-to-text lokal (server Apple hanya bila diizinkan), text-to-speech macOS, Indonesia/Inggris, deteksi akhir ucapan, percakapan berlanjut, barge-in opsional, push-to-talk (⌥⌘K), pengaturan suara/kecepatan/volume, riwayat lokal.
- **Perintah suara:** "Laras, gunakan Gemini/DeepSeek/Ollama", "kembali ke ChatGPT", "jalankan OpenClaw", buka/tutup aplikasi, buka website, cari file, buat catatan, volume, info sistem, pengingat, Apple Shortcuts, workflow.
- **OpenClaw:** deteksi CLI, versi, konfigurasi (port, mode autentikasi, endpoint), uji gateway, daftar agent, kirim tugas, cek progres dalam sesi yang sama, laporan terakhir. Protokol dari dokumentasi resmi (OpenAI-compatible `/v1/chat/completions`).
- **Memory Manager:** lihat, tambah, ubah, hapus, cari, sematkan, impor/ekspor JSON & Markdown; "Laras, ingat bahwa…".
- **Skill Manager:** buat, ubah, hapus, aktif/nonaktif, uji, impor/ekspor, grup, pemicu, instruksi, izin (jawab saja / otomatisasi Mac / OpenClaw); "Laras, setiap kali aku meminta…".
- **Automation Manager:** izin per jenis tindakan (izinkan/tanya/tolak), Shortcut tepercaya, workflow berbaris (buka, tutup, url, shortcut, tunggu, ucapkan, volume, catat, shell, applescript). Konfirmasi wajib untuk tindakan sensitif; ditunda saat Mac terkunci.
- Halaman baru: Suara, AI Provider, OpenClaw, Memori, Skill, Otomatisasi, Riwayat Percakapan, Statistik API. Izin macOS menampilkan Otomatisasi (Notes) dan Pengingat. Diagnostik: **Hapus seluruh data lokal**.

## 1.0.0 — 27 Desember 2026
Tahap 1–5.
- ChatGPT Desktop Voice otomatis: deep link `chatgpt://new-voice-conversation` + cadangan tombol Voice lewat Accessibility API, verifikasi, cegah percakapan ganda, deteksi akhir percakapan, cadangan ChatGPT Web.
- Wake word lokal (Apple Speech on-device + VAD), Hey/Halo/Hai Laras, Laras, custom, sensitivitas, kalibrasi, mode uji, ejaan alternatif, model bahasa khusus "Laras", pilihan bahasa lokal otomatis, deteksi Dikte mati.
- Menu bar, buka saat login, Always On (IOPMAssertion), pemulihan sleep/wake/perangkat audio, watchdog, penanganan layar terkunci.
- Skydive opsional (pintasan/sidebar), mati secara bawaan.
- Dashboard, Wake Word, ChatGPT Voice, Skydive, Mikrofon, Always On & Pintasan, Izin macOS, Diagnostik.
- Pintasan global ⌥⌘L dan ⌥⌘.
- GitHub Actions: unit test, build arm64, proyek Xcode (XcodeGen), tur layar, uji otomatisasi dengan aplikasi tiruan, uji wake word audio sintetis, DMG.
