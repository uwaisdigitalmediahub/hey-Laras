import SwiftUI
import AppKit
import HeyLarasCore

struct PermissionsView: View {
    @EnvironmentObject var engine: LarasEngine
    @State private var refresh = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Izin macOS", subtitle: "Hey Laras hanya meminta izin yang diperlukan. Semua bisa dicabut kapan saja di Pengaturan Sistem > Privasi & Keamanan.")
            Card {
                PermissionRow(title: "Mikrofon", detail: "Mendengar wake word. Audio diproses di memori saja.", state: Permissions.microphone,
                              request: { Task { _ = await Permissions.requestMicrophone(); refresh += 1 } }, open: { Permissions.openSettings(.microphone) })
                Divider()
                PermissionRow(title: "Pengenalan Ucapan", detail: "Mengubah suara jadi teks secara lokal untuk mencocokkan wake word.", state: Permissions.speech,
                              request: { Task { _ = await Permissions.requestSpeech(); refresh += 1 } }, open: { Permissions.openSettings(.speech) })
                Divider()
                PermissionRow(title: "Aksesibilitas", detail: "Membuka ChatGPT dan menekan tombol Voice tanpa mouse.", state: Permissions.accessibility,
                              request: { AXPermission.requestPrompt(); refresh += 1 }, open: { Permissions.openSettings(.accessibility) })
                Divider()
                PermissionRow(title: "Otomatisasi: Notes", detail: "Opsional. Membuat catatan lewat suara.", state: Permissions.automation(bundleID: "com.apple.Notes", ask: false),
                              request: { _ = Permissions.automation(bundleID: "com.apple.Notes", ask: true); refresh += 1 }, open: { Permissions.openSettings(.automation) })
                Divider()
                PermissionRow(title: "Pengingat", detail: "Opsional. Membuat pengingat lewat suara (diminta saat pertama dipakai).", state: Permissions.reminders,
                              request: { Task { _ = await Permissions.requestReminders(); refresh += 1 } }, open: { Permissions.openSettings(.reminders) })
                Divider()
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dikte macOS").font(.callout.weight(.medium))
                        Text("Pengenal ucapan Apple (juga yang lokal) hanya bekerja bila Dikte atau Siri menyala.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    let d = WakeWordDetector.dictationEnabled
                    PermissionBadge(state: d == true ? .granted : (d == false ? .denied : .unknown))
                    Button("Buka Pengaturan") {
                        if let u = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") { NSWorkspace.shared.open(u) }
                    }
                }
            }
            .id(refresh)
            Card("Tips", symbol: "lightbulb") {
                Text("Hey Laras belum ditandatangani sertifikat Apple Developer. Setiap kali Anda memasang versi baru, macOS bisa menganggapnya aplikasi lain: bila tombol Voice tidak bisa ditekan setelah update, buka Aksesibilitas, hapus Hey Laras (−), lalu tambahkan lagi (+) dari folder Applications.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Button("Periksa ulang") { refresh += 1 }
            }
        }
    }
}

struct PermissionRow: View {
    let title: String
    let detail: String
    let state: PermissionState
    let request: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            PermissionBadge(state: state)
            if state == .notDetermined { Button("Minta izin", action: request) }
            Button("Buka Pengaturan", action: open)
        }
    }
}

struct DiagnosticsView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var assistant: LarasAssistant
    @State private var report = ""
    @State private var scan = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Diagnostik", subtitle: "Pemeriksaan untuk mencari penyebab masalah. Laporan tidak berisi API key, password, atau isi percakapan.")
            Card("Laporan", symbol: "doc.text.magnifyingglass") {
                HStack {
                    Button("Buat laporan") { report = engine.diagnosticsReport() }
                    Button("Salin") { copy(report) }.disabled(report.isEmpty)
                    Button("Hapus log") { LarasLog.shared.clear() }
                }
                if !report.isEmpty { MonoBox(text: report) }
            }
            Card("Pindai UI ChatGPT", symbol: "rectangle.and.text.magnifyingglass") {
                Text("Menampilkan peran dan label tombol di jendela ChatGPT (bukan isi chat), untuk mencocokkan label tombol Voice. Label tombol di sidebar bisa memuat judul percakapan; jangan bagikan hasil ini ke orang lain bila tidak perlu.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Pindai sekarang") { scan = engine.chatgpt.scanUI() }
                    Button("Salin") { copy(scan) }.disabled(scan.isEmpty)
                }
                if !scan.isEmpty { MonoBox(text: scan) }
            }
            Card("Hapus seluruh data lokal", symbol: "trash") {
                Text("Menghapus memori, skill, workflow, riwayat percakapan, statistik API, pengaturan, log, dan semua API key Hey Laras di Keychain. Aplikasi kembali seperti baru dipasang.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Hapus seluruh data lokal…", role: .destructive) {
                    if confirmDestructive("Hapus seluruh data lokal Hey Laras?") { assistant.wipeAllData() }
                }
            }
            Card("Pemecahan masalah cepat", symbol: "wrench.and.screwdriver") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("• Wake word tidak terdeteksi: buka Wake Word > Uji, lihat teks yang terdengar, tambahkan ejaan alternatif atau naikkan sensitivitas.")
                    Text("• Sering salah aktif: turunkan sensitivitas, matikan \"Laras\" saja, perpanjang jeda antaraktivasi.")
                    Text("• ChatGPT terbuka tapi Voice tidak menyala: cek izin Aksesibilitas, lalu Pindai UI ChatGPT dan sesuaikan label.")
                    Text("• Setelah Mac bangun tidur Laras diam: Laras menyalakan ulang mikrofon otomatis dalam beberapa detik; bila tidak, tekan Start Listening.")
                }
                .font(.callout)
            }
        }
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

struct MonoBox: View {
    let text: String
    var body: some View {
        ScrollView {
            Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        }
        .frame(minHeight: 160, maxHeight: 340)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
    }
}
