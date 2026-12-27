# Pemecahan Masalah

| Gejala | Penyebab umum | Solusi |
|---|---|---|
| macOS bilang aplikasi tidak bisa dibuka | Belum ditandatangani Apple Developer | Sequoia: Pengaturan Sistem > Privasi & Keamanan > *Tetap Buka*. Sonoma: klik kanan > Buka. |
| Status Error: "Izin mikrofon belum diberikan" | Izin ditolak | Halaman *Izin macOS* > Buka Pengaturan > nyalakan Hey Laras. |
| "Bahasa id-ID belum bisa dikenali secara lokal" | Bahasa dikte Indonesia belum terpasang lokal | Biarkan *Pilih bahasa lokal lain otomatis* menyala (Laras memakai en-ID/en-US yang juga mengenali "Hey Laras"), atau pasang bahasa dikte di Pengaturan Sistem > Keyboard > Dikte. |
| Wake word tidak terdeteksi | Mikrofon jauh, sensitivitas rendah, nama terbaca lain | *Wake Word > Mode uji*: lihat teks yang terdengar. Tambahkan ejaan alternatif, naikkan sensitivitas ke 0,6–0,7, kalibrasi ulang mikrofon, dekatkan mikrofon. |
| Sering salah aktif | Sensitivitas tinggi, "Laras" saja aktif, TV/obrolan | Turunkan sensitivitas, matikan "Laras" saja, perpanjang jeda antaraktivasi. |
| ChatGPT terbuka tapi Voice tidak menyala | Izin Aksesibilitas, label tombol berubah, belum login | Cek izin Aksesibilitas (hapus & tambah lagi setelah update). *Diagnostik > Pindai UI ChatGPT* → salin label tombol Voice → tempel di *ChatGPT Voice > Label tombol*. Pastikan sudah login dan Voice tersedia di akun Anda. |
| Status "Tombol Voice ditekan, belum terverifikasi" | Label tanda Voice aktif berbeda | Pindai UI saat Voice aktif, salin label tombol akhiri/bisukan ke *Tanda Voice aktif*. Sementara itu pakai *Return to Standby* atau pintasan ⌥⌘. setelah selesai. |
| Laras tidak kembali standby setelah percakapan | Akhir percakapan tidak terdeteksi | Tekan *Return to Standby* (menu bar) atau ⌥⌘. Atur *Kembali ke standby otomatis setelah N menit*. |
| Setelah Mac bangun tidur Laras diam | Layanan audio belum siap | Laras mencoba ulang otomatis (2,5 dtk, lalu watchdog). Bila tetap diam: *Start Listening*. |
| Webcam USB dicabut | Perangkat hilang | Laras pindah ke mikrofon default dan mencoba ulang saat perangkat kembali. |
| Mac terkunci | macOS tidak mengizinkan membuka aplikasi | Laras memberi tahu lewat suara, buka kunci Mac, permintaan dilanjutkan (bawaan 3 menit). |
| Skydive tidak terbuka | Akun bukan Pro/Business Premium, pintasan berbeda, belum diaktifkan | Skydive hanya untuk ChatGPT Pro/Business Premium. Aktifkan di halaman Skydive dan isi pintasan yang sama dengan di ChatGPT. Control+Space bentrok dengan ganti sumber input macOS. |
| Pintasan global tidak bekerja | Bentrok dengan aplikasi lain | Ganti di *Always On & Pintasan* (tanda ✗ = format tidak dikenal). |
| "Buka saat login: Tidak ditemukan" | Aplikasi dijalankan dari DMG/Downloads | Pindahkan Hey Laras ke folder Applications. |
| CPU tinggi | Ruangan bising membuat pengenal ucapan sering jalan | Kalibrasi ulang, turunkan sensitivitas. Saat sunyi pemakaian CPU sangat rendah (lihat TEST_REPORT.md). |

## Mengumpulkan informasi untuk laporan bug
1. *Diagnostik > Buat laporan > Salin* (tidak berisi API key atau isi percakapan).
2. Bila soal ChatGPT: *Pindai UI ChatGPT* (perhatikan: label tombol sidebar bisa memuat judul percakapan).
3. Versi macOS dan versi ChatGPT tampil di laporan.

## ChatGPT Desktop "Tidak ditemukan"
- Hey Laras v1.1.0 hanya mengenali aplikasi lama (`com.openai.chat`). Aplikasi ChatGPT baru (versi 26.x) memakai `com.openai.codex`. Perbarui ke v1.1.1 atau lebih baru.
- Pastikan ChatGPT ada di folder Applications (bukan masih di DMG atau Downloads), buka sekali, lalu tekan **Periksa ulang**. Halaman ChatGPT Voice menampilkan lokasi yang diperiksa.
- Bila memakai bundle id lain, pilih Aplikasi > Bundle ID lain.

## ChatGPT baru terbuka, tetapi Voice tidak menyala
- Pastikan sudah login di ChatGPT dan Voice tersedia di akun itu.
- Laras memakai pintasan bawaan Voice ChatGPT Control + Shift + V. Bila Anda mengubah pintasan itu di pengaturan ChatGPT, isi pintasan yang sama di halaman ChatGPT Voice.
- Buka Diagnostik > Pindai UI ChatGPT saat ChatGPT terbuka untuk melihat label tombol, lalu sesuaikan pola label "ChatGPT baru".
