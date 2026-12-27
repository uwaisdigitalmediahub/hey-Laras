# Keamanan & Privasi

## Prinsip
- **Wake word diproses lokal.** Pengenal ucapan Apple dipakai dengan `requiresOnDeviceRecognition = true`. Bila bahasa yang dipilih tidak tersedia lokal, Hey Laras memakai bahasa lokal lain atau berhenti dengan pesan; tidak pernah beralih ke server untuk wake word.
- **Audio tidak disimpan.** Audio mikrofon hanya ada di memori (penyangga ±0,8 detik yang terus ditimpa) dan tidak pernah ditulis ke disk.
- **Tidak ada audio sebelum aktivasi.** Tidak ada audio yang dikirim ke mana pun sebelum Anda memanggil Laras. Mode ChatGPT memakai aplikasi ChatGPT resmi; audio percakapan diproses oleh ChatGPT sesuai kebijakan OpenAI.
- **Tanpa kredensial ChatGPT.** Hey Laras tidak membaca password, cookie, token sesi, atau data internal ChatGPT. Interaksi hanya lewat Accessibility API (menekan tombol yang terlihat).
- **API key di Keychain.** Kunci Gemini, DeepSeek, OpenAI, dan token OpenClaw disimpan di macOS Keychain (layanan `id.uwais.heylaras`), tidak di file pengaturan, tidak di log, tidak di repository.
- **Log disaring.** Log hanya di memori, dengan penyamaran otomatis pola kunci (`sk-…`, `AIza…`, `Bearer …`). Teks yang terdengar saat uji wake word hanya tampil di layar uji.
- **Izin minimum.** Mikrofon, Pengenalan Ucapan, Aksesibilitas wajib; Otomatisasi dan Pengingat hanya diminta saat fitur itu dipakai.
- **Tidak melemahkan macOS.** Tidak mematikan Gatekeeper atau SIP, tidak menyimpan password Mac, tidak melewati layar kunci. Saat Mac terkunci, permintaan disimpan sementara dan dijalankan setelah Anda membuka kunci; tindakan sensitif tidak dijalankan saat terkunci.
- **Konfirmasi tindakan sensitif.** Perintah terminal, AppleScript, menutup aplikasi, Shortcut yang belum tepercaya, dan perintah yang menyebut mengirim pesan/email, membayar, menghapus, atau membagikan data selalu meminta konfirmasi.
- **API berbayar butuh izin.** Provider berbayar tidak dipakai sampai Anda menyimpan kunci dan mencentang persetujuan pemakaian.
- **Hapus semua data.** Diagnostik > *Hapus seluruh data lokal* (mulai v1.1) menghapus database, pengaturan, log, dan kunci Keychain milik Hey Laras.

## Tanda tangan kode
Rilis GitHub ditandatangani **ad-hoc** (tanpa sertifikat Apple Developer) dan **tidak dinotarisasi**. Akibatnya macOS menampilkan peringatan saat pertama dibuka, dan izin Aksesibilitas bisa perlu diberikan ulang setelah update. Untuk distribusi luas, tanda tangani dengan Developer ID dan notarisasi (`codesign --options runtime` + `notarytool`).

## Melaporkan masalah keamanan
Buka issue privat di repository ini atau hubungi pemilik repository. Jangan sertakan API key atau data pribadi di laporan.
