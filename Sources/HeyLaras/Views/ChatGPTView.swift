import SwiftUI
import HeyLarasCore

struct ChatGPTView: View {
    @EnvironmentObject var engine: LarasEngine
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "ChatGPT Voice", subtitle: "Fitur utama. Laras membuka aplikasi ChatGPT dan menyalakan Voice memakai Accessibility API, dengan akun ChatGPT yang sudah login. Tidak memakai API berbayar.")

            Card("ChatGPT Desktop di Mac ini", symbol: "desktopcomputer") {
                let i = engine.chatgptInfo
                StatRow(label: "Status", value: i.installed ? "Terpasang (\(i.flavor.label))" : "Tidak ditemukan", color: i.installed ? .green : .orange)
                if i.installed {
                    StatRow(label: "Versi", value: i.version)
                    StatRow(label: "Bundle ID", value: i.bundleID)
                    StatRow(label: "Lokasi", value: i.path)
                    StatRow(label: "Sedang berjalan", value: i.running ? "Ya" : "Tidak")
                    if i.found.count > 1 {
                        Text("Juga ditemukan: " + i.found.dropFirst().joined(separator: "; "))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Yang diperiksa: " + i.searched.joined(separator: ", ") + ". Pasang ChatGPT dari chatgpt.com/download, pindahkan ke folder Applications, buka sekali, lalu tekan Periksa ulang.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Picker("Aplikasi", selection: $engine.settings.chatgpt.appSelection) {
                    ForEach(ChatGPTAppSelection.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: engine.settings.chatgpt.appSelection) { _, _ in engine.refreshChatGPTInfo() }
                if engine.settings.chatgpt.appSelection == .custom {
                    HStack {
                        Text("Bundle ID")
                        TextField("com.openai.codex", text: $engine.settings.chatgpt.bundleID).textFieldStyle(.roundedBorder)
                    }
                }
                Text("Sejak Juli 2026 OpenAI memakai aplikasi ChatGPT baru (gabungan Chat, Work, dan Codex, bundle id com.openai.codex). Di sana Laras menekan tombol Voice lewat Aksesibilitas, atau memakai pintasan bawaan Voice ChatGPT (Control + Shift + V, hasil pemeriksaan versi 26.1218), lalu memastikan percakapan benar-benar aktif. Aplikasi lama bernama ChatGPT Classic (com.openai.chat); menurut OpenAI aplikasi itu berhenti 30 Januari 2027. Untuk Classic, Laras mencoba rute chatgpt://new-voice-conversation dulu.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Pintasan Voice di ChatGPT baru")
                    TextField("ctrl+shift+v", text: $engine.settings.chatgpt.unifiedVoiceShortcut).textFieldStyle(.roundedBorder).frame(width: 140)
                }
                Toggle("ChatGPT Classic: coba deep link chatgpt://new-voice-conversation dulu", isOn: $engine.settings.chatgpt.useDeepLink)
                HStack {
                    Button("Periksa ulang") { engine.refreshChatGPTInfo() }
                    Button(testing ? "Menguji…" : "Test ChatGPT Voice") {
                        testing = true
                        Task { await engine.startChatGPTVoice(); testing = false }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(testing)
                    Button("Test ChatGPT Web") { Task { await engine.startChatGPTVoice(forceTarget: .web) } }
                }
            }

            Card("Cara membuka", symbol: "arrow.right.circle") {
                Picker("Target", selection: $engine.settings.chatgpt.target) {
                    ForEach(ChatGPTTarget.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Coba ChatGPT Web bila Desktop gagal", isOn: $engine.settings.chatgpt.fallbackToWeb)
                Picker("Percakapan", selection: $engine.settings.chatgpt.start) {
                    ForEach(ConversationStart.allCases) { Text($0.label).tag($0) }
                }
                HStack {
                    Text("Kembali ke standby otomatis setelah")
                    TextField("", value: $engine.settings.autoStandbyMinutes, format: .number).frame(width: 60).textFieldStyle(.roundedBorder)
                    Text("menit (0 = tidak pernah)")
                }
                Text("Saat Voice aktif, mikrofon dilepas dan wake word dimatikan, jadi suara ChatGPT tidak bisa memicu Laras. Laras kembali standby saat Voice diakhiri di ChatGPT, saat ChatGPT ditutup, atau lewat tombol Return to Standby / pintasan.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Card("ChatGPT Web", symbol: "safari") {
                TextField("Alamat", text: $engine.settings.chatgpt.webURL).textFieldStyle(.roundedBorder)
                TextField("Bundle ID browser (kosong = browser default), mis. com.google.Chrome", text: $engine.settings.chatgpt.browserBundleID).textFieldStyle(.roundedBorder)
                Text("Pastikan sudah login di chatgpt.com dan izinkan mikrofon untuk situs itu. Laras tidak membaca password, cookie, atau token sesi.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Card("Label tombol (lanjutan)", symbol: "tag") {
                Text("Pisahkan dengan koma, huruf besar/kecil tidak berpengaruh. Lihat label asli lewat Diagnostik > Pindai UI ChatGPT.")
                    .font(.caption).foregroundStyle(.secondary)
                PatternEditor(title: "Tombol Voice", matcher: $engine.settings.chatgpt.voiceButton)
                PatternEditor(title: "Tanda Voice aktif", matcher: $engine.settings.chatgpt.activeIndicator)
                PatternEditor(title: "Tombol akhiri Voice", matcher: $engine.settings.chatgpt.endButton)
                PatternEditor(title: "Menu percakapan baru", matcher: $engine.settings.chatgpt.newChatMenu)
                Text("ChatGPT baru").font(.subheadline.weight(.semibold)).padding(.top, 4)
                PatternEditor(title: "Tombol Voice", matcher: $engine.settings.chatgpt.unifiedVoiceButton)
                PatternEditor(title: "Tanda Voice aktif", matcher: $engine.settings.chatgpt.unifiedActiveIndicator)
                PatternEditor(title: "Tombol akhiri Voice", matcher: $engine.settings.chatgpt.unifiedEndButton)
                PatternEditor(title: "Menu percakapan baru", matcher: $engine.settings.chatgpt.unifiedNewChatMenu)
                HStack {
                    Text("Batas waktu buka/cari/verifikasi (dtk)")
                    TextField("", value: $engine.settings.chatgpt.launchTimeout, format: .number).frame(width: 50)
                    TextField("", value: $engine.settings.chatgpt.findTimeout, format: .number).frame(width: 50)
                    TextField("", value: $engine.settings.chatgpt.verifyTimeout, format: .number).frame(width: 50)
                }
                .textFieldStyle(.roundedBorder)
                Button("Kembalikan label bawaan") { engine.settings.chatgpt = ChatGPTConfig() }
            }
        }
        .onAppear { engine.refreshChatGPTInfo() }
    }
}

struct PatternEditor: View {
    let title: String
    @Binding var matcher: AXLabelMatcher

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout.weight(.medium))
            TextField("Cocok bila mengandung", text: Binding(
                get: { matcher.include.joined(separator: ", ") },
                set: { matcher.include = split($0) }))
            .textFieldStyle(.roundedBorder)
            TextField("Abaikan bila mengandung", text: Binding(
                get: { matcher.exclude.joined(separator: ", ") },
                set: { matcher.exclude = split($0) }))
            .textFieldStyle(.roundedBorder)
        }
    }

    func split(_ s: String) -> [String] {
        s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

struct SkydiveView: View {
    @EnvironmentObject var engine: LarasEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Skydive", subtitle: "Agen ChatGPT di Mac yang bisa melihat layar dan mengerjakan tugas. Opsional dan tidak pernah jadi mode bawaan.")
            Card("Ketersediaan", symbol: "checkmark.shield") {
                Text("Menurut pusat bantuan OpenAI, Skydive ada di aplikasi ChatGPT untuk Mac versi terbaru, untuk akun Pro (100, 200, 500) atau Business dengan kursi Premium, dan masih diluncurkan bertahap. Akun Plus tidak termasuk. Skydive memakai jatah penggunaan tersendiri.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Text("Laras tidak pernah menyalakan Skydive tanpa perintah Anda, dan tidak mencoba melewati batas kuota akun.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Card("Pengaturan", symbol: "gearshape") {
                Toggle("Aktifkan perintah Skydive", isOn: $engine.settings.skydiveEnabled)
                HStack {
                    Text("Pintasan Skydive")
                    TextField("ctrl+space", text: $engine.settings.skydiveShortcut).textFieldStyle(.roundedBorder).frame(width: 180)
                    if !engine.settings.skydiveShortcut.isEmpty && KeyShortcut.parse(engine.settings.skydiveShortcut) == nil {
                        Text("Format tidak dikenali").foregroundStyle(.red).font(.caption)
                    }
                }
                Text("Bawaan OpenAI: Control + Space (bisa diubah di ChatGPT > Settings > Keyboard shortcuts). Isi sama persis dengan pintasan di ChatGPT Anda. Catatan: Control + Space juga pintasan ganti sumber input macOS; kalau bentrok, ganti salah satunya. Kosongkan untuk memakai item Skydive di sidebar.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                PatternEditor(title: "Label item Skydive di sidebar", matcher: $engine.settings.skydiveSidebar)
                Text("Contoh perintah: \"Hey Laras, buka Skydive\" atau \"Laras, bantu aku mengendalikan komputer\".")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Test Skydive") { Task { await engine.startSkydive() } }
                    .disabled(!engine.settings.skydiveEnabled)
            }
        }
    }
}
