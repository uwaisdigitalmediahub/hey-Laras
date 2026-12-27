# Arsitektur Hey Laras

## Ringkas
```
Mikrofon ─► AudioCapture (AVAudioEngine, mono 16 kHz)
               │
               ▼
        WakeWordDetector ──── VAD energi (selalu jalan, murah)
               │                   │ ada suara
               │                   ▼
               │        SFSpeechRecognizer (on-device) ◄── penyangga 0,8 dtk (memori)
               │                   │ teks
               │                   ▼
               │            WakeWordMatcher ("hey/halo/hai laras", custom, ejaan alternatif)
               ▼
          LarasEngine (state machine, @MainActor)
               │  CommandParser: sisa kalimat → perintah
               ├─► ChatGPTController ──► ChatGPT Desktop (Accessibility API) / ChatGPT Web
               ├─► Skydive (pintasan atau item sidebar, hanya atas perintah)
               ├─► LarasAssistant (mode AI internal, OpenClaw, otomatisasi Mac, memori, skill)
               └─► Pemulihan: SystemEventMonitor (kunci/sleep/wake), AudioDevices.Monitor, watchdog
```

## Modul (`Sources/HeyLarasCore`)
| Folder | Isi |
|---|---|
| `Model/` | `LarasState` + `LarasStateMachine` (Standby, Listening, Wake Word Detected, Launching, Connecting, Conversation Active, Conversation Ended, Thinking, Speaking, Executing, Muted, Paused, Error), `AppSettings` (JSON di UserDefaults, gabung otomatis dengan nilai bawaan saat versi baru menambah kolom). |
| `Audio/` | `AudioDevices` (CoreAudio: daftar input/output, USB/bawaan/Bluetooth, pemantau perubahan perangkat), `AudioCapture` (AVAudioEngine, pilih perangkat via `kAudioOutputUnitProperty_CurrentDevice`, opsi voice processing Apple, konversi ke 16 kHz mono). |
| `WakeWord/` | `VoiceActivityDetector` (RMS dBFS, lantai kebisingan adaptif, sensitivitas, hangover), `TimedRingBuffer`, `WakeWordMatcher` (normalisasi, toleransi ejaan, aturan anti salah aktif), `WakeWordDetector` (menggabungkan VAD + pengenal ucapan lokal + jeda antaraktivasi + masa tunggu perintah lanjutan). |
| `ChatGPT/` | `AXHelper` (pembungkus Accessibility API, pencari elemen berdasarkan pola label, dump pohon UI), `ChatGPTController` (buka/aktifkan ChatGPT, percakapan baru via menu, cari & tekan tombol Voice, verifikasi, deteksi akhir percakapan, cadangan ChatGPT Web, Skydive), `KeyShortcut` + `HotKeyCenter` (pintasan global Carbon, tanpa izin tambahan). |
| `System/` | `PowerManager` (IOPMAssertion PreventUserIdleSystemSleep), `LoginItem` (SMAppService), `SystemEventMonitor` (layar terkunci, sleep/wake, layar mati), `ProcessStats` (CPU/RAM proses), `Permissions`, `SpeechOutput` (AVSpeechSynthesizer). |
| `Commands/` | `CommandParser` berbasis aturan (Indonesia/Inggris, tanpa AI): Skydive, standby, ganti provider, OpenClaw, buka/tutup aplikasi, website, cari file, catatan, volume, info sistem, pengingat, Shortcuts, workflow, "ingat bahwa…", "setiap kali aku…". |
| `Engine/` | `LarasEngine` (orkestrasi, pemulihan, diagnostik) dan `LarasAssistant` (mode AI internal, perintah Mac, konfirmasi). |
| `AI/`, `OpenClaw/`, `Storage/`, `Automation/`, `Speech/` | Provider AI (OpenAI-compatible + Gemini), gateway OpenClaw, SQLite + Keychain, otomatisasi Mac + kebijakan konfirmasi, speech-to-text untuk mode internal. |

Aplikasi SwiftUI (`Sources/HeyLaras`) berisi menu bar (`MenuBarExtra`), jendela dashboard (`NSWindow` + `NSHostingView`, muncul di Dock hanya saat terbuka), halaman-halaman pengaturan, dan mode uji CI (`--tour`, `--ax-selftest`, `--selftest-wake`, `--mock-chatgpt`, `--safe-mode`, `--report-after`).

## Integrasi ChatGPT (hasil verifikasi)
Diperiksa Desember 2026 terhadap ChatGPT untuk macOS versi publik terbaru (lihat `TEST_REPORT.md`):
- **Pintasan keyboard Voice:** tidak ada (permintaan fitur di forum OpenAI, Juni 2026; belum ada jadwal). Pintasan yang ada: Option+Space (chat bar), Cmd+Shift+1/2 (bagikan layar/jendela), Cmd+. (hentikan respons).
- **URL scheme:** `chatgpt://`, `openai://` terdaftar, tetapi tidak ada dokumentasi rute untuk Voice. Tidak dipakai untuk menyalakan Voice.
- **App Intents / Shortcuts / AppleScript:** tidak ada di bundle.
- Karena itu dipakai **Metode B (Accessibility)**: Laras mencari tombol berdasarkan labelnya (bisa diatur), mengecualikan tombol dikte, menekan dengan `AXPress` (cadangan: klik di tengah tombol pada posisinya saat itu, bukan koordinat statis), lalu memverifikasi tanda "Voice aktif". Ada retry, batas waktu, dan pesan langkah penyelesaian. Tidak pernah melaporkan berhasil bila tidak terverifikasi (status "belum terverifikasi" ditampilkan jujur).
- **Metode C (ChatGPT Web):** membuka chatgpt.com di browser, mengaktifkan pohon aksesibilitas web (Chromium: `AXManualAccessibility`), lalu memakai pencari tombol yang sama.

## Siklus percakapan
1. Standby: hanya VAD (CPU sangat rendah). Saat ada suara → Listening (pengenal ucapan lokal maks. 7 detik).
2. Wake word cocok → tunggu sebentar (bawaan 0,8 dtk) kalau ada perintah lanjutan → jalankan.
3. Sebelum membuka ChatGPT, **mikrofon dilepas** dan deteksi dihentikan → tidak ada rebutan mikrofon, suara ChatGPT tidak bisa memicu Laras.
4. Conversation Active: pemantauan ringan tiap 2 detik (apakah ChatGPT masih berjalan, apakah tanda Voice aktif masih ada).
5. Voice diakhiri / ChatGPT ditutup / batas waktu / tombol Return to Standby → Conversation Ended → mikrofon dinyalakan lagi setelah jeda (bawaan 1,5 dtk) dan jeda antaraktivasi direset.

## Always On & pemulihan
- `IOPMAssertion` mencegah idle system sleep; layar tetap boleh mati.
- Sebelum sleep mikrofon dilepas; setelah wake dinyalakan ulang otomatis (2,5 dtk).
- Perubahan perangkat audio (CoreAudio listener + `AVAudioEngineConfigurationChange`) → mulai ulang mikrofon.
- Watchdog 10 detik dengan jeda bertingkat (10 → 300 detik) bila layanan audio mati.
- Layar terkunci: permintaan disimpan (bawaan 3 menit), pemberitahuan suara, dijalankan setelah dibuka.

## Mengapa tidak Porcupine / Core ML khusus?
- Porcupine butuh AccessKey dari akun Picovoice (dan model kustom "Laras" dibuat di konsol mereka). Spesifikasi meminta prioritas gratis tanpa langganan.
- Model Core ML kustom butuh ratusan rekaman "Hey Laras" untuk dilatih; belum tersedia.
- Pengenal ucapan Apple on-device gratis, sudah ada di macOS, mendukung kata custom tanpa pelatihan, dan dengan gerbang VAD tetap hemat CPU. Kekurangannya: akurasi bergantung bahasa yang tersedia lokal; diatasi dengan ejaan alternatif, bahasa cadangan lokal, dan pencocokan toleran.

## Mode AI internal (v1.1)
```
Wake word ─► LarasEngine.execute
               ├─ provider aktif = ChatGPT → ChatGPTController (bawaan)
               └─ provider lain → LarasAssistant.startConversation
                      loop: SpeechListener (STT lokal + VAD akhir ucapan)
                            → CommandParser (perintah Mac / ganti provider / OpenClaw / ingat / skill)
                            → AIClient (Gemini generateContent | OpenAI-compatible chat/completions)
                               + memori relevan (SQLite) + skill yang cocok + riwayat 10 giliran
                            → SpeechOutput (TTS) dengan barge-in opsional
                      selesai: "selesai/sudah/stop", 2× hening, Return to Standby
```
- `AIClient`: satu jalur untuk OpenAI, DeepSeek (`https://api.deepseek.com`), Ollama (`http://localhost:11434/v1`), gateway OpenClaw (`http://127.0.0.1:18789/v1`), dan jalur khusus Gemini (`x-goog-api-key`, `systemInstruction`, `usageMetadata`). Uji koneksi = daftar model (tanpa token).
- `LarasStore` (SQLite, `~/Library/Application Support/Hey Laras/laras.sqlite`): memori, skill, riwayat, pemakaian API, workflow.
- `MacAutomation`: NSWorkspace (aplikasi, website), `mdfind` (file), AppleScript (Notes, volume), EventKit (pengingat), `/usr/bin/shortcuts`, `zsh -lc` (hanya dengan konfirmasi), IOKit (baterai), getifaddrs (IP).
- `ConfirmationPolicy`: terminal, AppleScript, menutup aplikasi, Shortcut belum tepercaya, dan teks yang menyebut kirim/bayar/hapus/bagikan selalu dikonfirmasi; tindakan ditunda saat Mac terkunci.
- OpenClaw: deteksi CLI di lokasi umum (Homebrew, npm global, nvm, bun, volta), `openclaw --version`, petunjuk konfigurasi dibaca dengan regex tanpa mengambil token; sesi berlanjut lewat kolom `user` = `heylaras:<sesi>`.
