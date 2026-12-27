# Hey Laras – Personal AI Assistant for macOS

Asisten suara pribadi untuk Mac, dioptimalkan untuk **Mac mini M4**. Ucapkan **"Hey Laras"**, dan Laras membuka **aplikasi ChatGPT** (ChatGPT baru `com.openai.codex` atau ChatGPT Classic `com.openai.chat`) lalu menyalakan **Voice** otomatis dengan akun ChatGPT yang sudah login. Fungsi utama tidak memakai API berbayar.

## Cara kerja singkat
1. Laras mendengarkan di latar belakang (menu bar). Deteksi wake word berjalan **lokal** di Mac (Apple Speech on-device + deteksi aktivitas suara). Audio tidak disimpan dan tidak dikirim sebelum Anda memanggil.
2. "Hey Laras" → Laras melepas mikrofon, membuka ChatGPT, menyalakan Voice (deep link `chatgpt://new-voice-conversation`, cadangan tombol Voice lewat Aksesibilitas), lalu **memverifikasi** Voice benar-benar aktif.
3. Setelah Voice diakhiri, Laras kembali standby.

Contoh: "Hey Laras" (ChatGPT Voice) · "Hey Laras, buka Skydive" (opsional) · "Laras, gunakan Gemini" · "Laras, jalankan OpenClaw" · "Hey Laras, buka Safari" · "Laras, ingat bahwa…" · ⌥⌘L panggil Laras · ⌥⌘. kembali standby · ⌥⌘K push-to-talk.

## Unduh
Halaman **Releases** → `HeyLaras-vX.Y.Z.dmg`. Lihat [INSTALLATION.md](INSTALLATION.md) untuk membuka aplikasi yang belum ditandatangani Apple Developer dan izin yang dibutuhkan.

## Fitur per versi
| Versi | Isi |
|---|---|
| 1.0 | ChatGPT Voice otomatis, wake word lokal, menu bar, Always On, Skydive opsional, dashboard, diagnostik |
| 1.1 | AI provider opsional (Gemini, DeepSeek, OpenAI, Ollama), percakapan suara internal, OpenClaw, memori, skill, otomatisasi Mac, statistik API, hapus seluruh data |

## Dokumentasi
[INSTALLATION.md](INSTALLATION.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [TROUBLESHOOTING.md](TROUBLESHOOTING.md) · [TEST_REPORT.md](TEST_REPORT.md) · [SECURITY.md](SECURITY.md) · [CHANGELOG.md](CHANGELOG.md)

## Build dari source
```bash
swift test && ./scripts/build-app.sh && ./scripts/make-dmg.sh
```
Buka di Xcode: `Package.swift`, atau `xcodegen generate` untuk `HeyLaras.xcodeproj`.

## Status jujur
Diuji otomatis di GitHub Actions (macOS 15, Apple Silicon). **Belum diuji di Mac mini pengguna, dengan mikrofon sungguhan, atau dengan ChatGPT yang login.** Rinciannya di [TEST_REPORT.md](TEST_REPORT.md).
