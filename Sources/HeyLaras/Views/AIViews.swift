import SwiftUI
import AppKit
import AVFoundation
import HeyLarasCore

struct VoiceSettingsView: View {
    @EnvironmentObject var engine: LarasEngine
    @State private var voices: [AVSpeechSynthesisVoice] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Suara", subtitle: "Suara Laras (text-to-speech lokal macOS) dan pengenal ucapan untuk mode AI internal.")
            Card("Suara Laras", symbol: "speaker.wave.2") {
                Picker("Bahasa", selection: $engine.settings.ttsLanguage) {
                    Text("Bahasa Indonesia").tag("id-ID")
                    Text("English (US)").tag("en-US")
                    Text("English (UK)").tag("en-GB")
                }
                Picker("Suara", selection: $engine.settings.ttsVoiceID) {
                    Text("Otomatis").tag("")
                    ForEach(voices.filter { $0.language.hasPrefix(String(engine.settings.ttsLanguage.prefix(2))) }, id: \.identifier) { v in
                        Text("\(v.name) (\(v.language))\(v.quality == .enhanced || v.quality == .premium ? " ★" : "")").tag(v.identifier)
                    }
                }
                HStack {
                    Text("Kecepatan")
                    Slider(value: $engine.settings.ttsRate, in: 0.3...0.65)
                    Text(String(format: "%.2f", engine.settings.ttsRate)).monospacedDigit().frame(width: 44)
                }
                HStack {
                    Text("Volume")
                    Slider(value: $engine.settings.ttsVolume, in: 0.1...1)
                    Text("\(Int(engine.settings.ttsVolume * 100))%").monospacedDigit().frame(width: 44)
                }
                Button("Dengarkan contoh") { engine.speech.speak("Halo, saya Laras. Ada yang bisa saya bantu?") }
                Text("Suara yang lebih alami bisa diunduh di Pengaturan Sistem > Aksesibilitas > Konten Lisan > Suara Sistem.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Card("Mendengarkan (mode AI internal)", symbol: "waveform.and.mic") {
                Picker("Bahasa pengenalan", selection: $engine.settings.sttLocale) {
                    ForEach(["id-ID", "en-US", "en-GB", "ms-MY"], id: \.self) { l in
                        let st = WakeWordDetector.status(localeID: l)
                        Text("\(l)\(st.onDevice ? " (lokal)" : " (butuh server Apple)")").tag(l)
                    }
                }
                Toggle("Izinkan pengenalan di server Apple bila bahasa tidak tersedia lokal", isOn: $engine.settings.allowServerSpeech)
                Text("Mati = audio tidak pernah keluar dari Mac. Hidup = setelah Anda memanggil Laras, suara perintah bisa dikirim ke Apple untuk diubah jadi teks.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Akhir ucapan setelah hening")
                    Slider(value: $engine.settings.endOfSpeechMs, in: 600...2500, step: 100)
                    Text("\(Int(engine.settings.endOfSpeechMs)) ms").monospacedDigit().frame(width: 64)
                }
                Stepper("Akhiri percakapan setelah \(engine.settings.conversationSilenceTurns)× tidak ada jawaban", value: $engine.settings.conversationSilenceTurns, in: 1...5)
                Toggle("Barge-in: boleh menyela saat Laras bicara", isOn: $engine.settings.bargeIn)
                Text("Paling baik dengan headset atau mikrofon terpisah dari speaker.").font(.caption).foregroundStyle(.secondary)
                ShortcutField(title: "Push-to-talk (bicara ke Laras)", text: $engine.settings.hotkeyPushToTalk)
                Toggle("Simpan riwayat percakapan di Mac ini", isOn: $engine.settings.historyEnabled)
            }
        }
        .onAppear { voices = SpeechOutput.voices() }
    }
}

struct AIProviderView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var assistant: LarasAssistant

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "AI Provider", subtitle: "Opsional. Fungsi utama tetap ChatGPT Desktop Voice tanpa API key. API berbayar hanya dipakai bila Anda mengizinkannya.")
            Card("Provider aktif", symbol: "cpu") {
                Picker("Saat Anda memanggil Laras", selection: Binding(
                    get: { engine.settings.activeProvider },
                    set: { p in if p == .chatgpt || assistant.readiness(p) == nil { engine.settings.activeProvider = p } })) {
                    ForEach(ProviderKind.allCases) { p in
                        Text(p.label + (p != .chatgpt && assistant.readiness(p) != nil ? " (belum siap)" : "")).tag(p)
                    }
                }
                Text("Perintah suara: \"Laras, gunakan Gemini\", \"Laras, gunakan Ollama\", \"Laras, kembali ke ChatGPT\".")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $engine.settings.providers.systemPrompt)
                    .font(.callout).frame(height: 70)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2)))
                Text("Instruksi kepribadian Laras untuk semua provider.").font(.caption).foregroundStyle(.secondary)
            }
            ProviderCard(kind: .gemini, note: "Kunci dari Google AI Studio. Harga lihat ai.google.dev/pricing.")
            ProviderCard(kind: .deepseek, note: "Kunci dari platform.deepseek.com. Model saat ini: deepseek-flash, deepseek-v4-pro.")
            ProviderCard(kind: .openai, note: "API OpenAI terpisah dari langganan ChatGPT Plus dan ditagih per token.")
            ProviderCard(kind: .ollama, note: "Gratis dan lokal. Pasang Ollama, lalu misalnya: ollama pull llama3.2")
        }
    }
}

struct ProviderCard: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var assistant: LarasAssistant
    let kind: ProviderKind
    let note: String
    @State private var key = ""
    @State private var hasKey = false
    @State private var models: [String] = []
    @State private var status = ""
    @State private var busy = false

    var cfg: Binding<ProviderConfig> {
        Binding(get: { engine.settings.providers[kind]! }, set: { engine.settings.providers[kind] = $0 })
    }

    var body: some View {
        Card(kind.label, symbol: kind == .ollama ? "house" : "cloud") {
            Text(note).font(.caption).foregroundStyle(.secondary)
            if assistant.ai.requiresKey(kind) {
                HStack {
                    SecureField(hasKey ? "Tersimpan di Keychain (isi untuk mengganti)" : "API key", text: $key).textFieldStyle(.roundedBorder)
                    Button("Simpan") { Keychain.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: kind.rawValue); key = ""; hasKey = Keychain.has(kind.rawValue) }
                        .disabled(key.isEmpty)
                    if hasKey { Button("Hapus", role: .destructive) { Keychain.delete(kind.rawValue); hasKey = false } }
                }
                Toggle("Saya mengizinkan Laras memakai API berbayar ini", isOn: cfg.allowPaidUse)
            }
            HStack {
                Text("Base URL").frame(width: 90, alignment: .leading)
                TextField("", text: cfg.baseURL).textFieldStyle(.roundedBorder)
            }
            HStack {
                Text("Model").frame(width: 90, alignment: .leading)
                TextField("nama model", text: cfg.model).textFieldStyle(.roundedBorder)
                if !models.isEmpty {
                    Menu("Pilih") { ForEach(models, id: \.self) { m in Button(m) { cfg.wrappedValue.model = m } } }.frame(width: 80)
                }
            }
            HStack(spacing: 16) {
                HStack { Text("Temperature"); TextField("", value: cfg.temperature, format: .number).frame(width: 50) }
                HStack { Text("Max tokens"); TextField("", value: cfg.maxTokens, format: .number).frame(width: 60) }
                HStack { Text("Timeout"); TextField("", value: cfg.timeout, format: .number).frame(width: 50); Text("dtk") }
            }
            .textFieldStyle(.roundedBorder)
            if kind != .ollama {
                HStack(spacing: 16) {
                    HStack { Text("Harga input / 1 jt token $"); TextField("", value: cfg.priceInputPerMillion, format: .number).frame(width: 60) }
                    HStack { Text("output $"); TextField("", value: cfg.priceOutputPerMillion, format: .number).frame(width: 60) }
                }
                .textFieldStyle(.roundedBorder)
                Text("Isi dari halaman harga resmi agar perkiraan biaya di Statistik API akurat.").font(.caption2).foregroundStyle(.secondary)
            }
            HStack {
                Button(busy ? "Menguji…" : "Test koneksi") {
                    busy = true
                    Task { status = await assistant.testProvider(kind); models = await assistant.models(kind); busy = false }
                }
                .disabled(busy)
                if let r = assistant.readiness(kind) { Text(r).font(.caption).foregroundStyle(.orange) }
                else { Label("Siap", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green) }
            }
            if !status.isEmpty { Text(status).font(.caption).textSelection(.enabled) }
            Text("Test koneksi hanya mengambil daftar model, tidak memakai token.").font(.caption2).foregroundStyle(.secondary)
        }
        .onAppear { hasKey = Keychain.has(kind.rawValue) }
    }
}

struct OpenClawView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var assistant: LarasAssistant
    @State private var token = ""
    @State private var hasToken = false
    @State private var task = ""
    @State private var busy = false
    @State private var result = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "OpenClaw", subtitle: "Mode terpisah dari ChatGPT Voice: Laras meneruskan instruksi suara ke agent OpenClaw di Mac ini lewat gateway lokal.")
            Card("Deteksi", symbol: "magnifyingglass") {
                if let st = assistant.openClawStatus {
                    StatRow(label: "CLI openclaw", value: st.cliPath ?? "Tidak ditemukan", color: st.cliPath == nil ? .orange : .primary)
                    StatRow(label: "Versi", value: st.version ?? "-")
                    StatRow(label: "Konfigurasi", value: st.configPath ?? "Tidak ditemukan (~/.openclaw/openclaw.json)")
                    StatRow(label: "Port gateway (konfigurasi)", value: st.configPort.map { "\($0)" } ?? "bawaan 18789")
                    StatRow(label: "Mode autentikasi", value: st.authModeInConfig ?? "-")
                    StatRow(label: "Endpoint chat completions", value: st.chatEndpointEnabledInConfig.map { $0 ? "Aktif" : "Mati" } ?? "Tidak terbaca",
                            color: st.chatEndpointEnabledInConfig == true ? .green : .orange)
                    StatRow(label: "Gateway", value: st.gatewayReachable ? "Terhubung" : "Belum terhubung", color: st.gatewayReachable ? .green : .orange)
                    Text(st.gatewayMessage).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Belum diperiksa.").foregroundStyle(.secondary)
                }
                Button(busy ? "Memeriksa…" : "Periksa OpenClaw") { busy = true; Task { await assistant.refreshOpenClaw(); busy = false } }.disabled(busy)
            }
            Card("Koneksi gateway", symbol: "network") {
                HStack {
                    Text("Base URL").frame(width: 80, alignment: .leading)
                    TextField("", text: $engine.settings.providers.openclaw.baseURL).textFieldStyle(.roundedBorder)
                }
                HStack {
                    SecureField(hasToken ? "Token tersimpan di Keychain" : "Token atau password gateway", text: $token).textFieldStyle(.roundedBorder)
                    Button("Simpan") { Keychain.set(token, for: ProviderKind.openclaw.rawValue); token = ""; hasToken = Keychain.has("openclaw") }.disabled(token.isEmpty)
                    if hasToken { Button("Hapus", role: .destructive) { Keychain.delete("openclaw"); hasToken = false } }
                }
                HStack {
                    Text("Agent").frame(width: 80, alignment: .leading)
                    TextField("openclaw/default", text: $engine.settings.providers.openclaw.model).textFieldStyle(.roundedBorder)
                    if let agents = assistant.openClawStatus?.agents, !agents.isEmpty {
                        Menu("Pilih") { ForEach(agents, id: \.self) { a in Button(a) { engine.settings.providers.openclaw.model = a } } }.frame(width: 80)
                    }
                }
                Text("Untuk mengaktifkan endpoint, tambahkan di ~/.openclaw/openclaw.json lalu restart gateway:")
                    .font(.caption).foregroundStyle(.secondary)
                Text("gateway: { http: { endpoints: { chatCompletions: { enabled: true } } } }")
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Text("Token gateway memberi akses penuh ke agent. Laras menyimpannya di Keychain dan hanya mengirimnya ke alamat lokal di atas.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Card("Kirim tugas", symbol: "paperplane") {
                TextField("Contoh: rangkum email penting hari ini", text: $task).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Kirim ke OpenClaw") {
                        busy = true
                        Task { result = await assistant.ask(task, provider: .openclaw); busy = false }
                    }.disabled(task.isEmpty || busy)
                    Button("Mulai sesi baru") { engine.settings.openClawSession = UUID().uuidString }
                }
                Text("Perintah suara: \"Laras, jalankan OpenClaw\" (mode OpenClaw), \"Laras, OpenClaw cek progres tugas tadi\".")
                    .font(.caption).foregroundStyle(.secondary)
                if !result.isEmpty { MonoBox(text: result) }
                if !assistant.lastOpenClawReport.isEmpty {
                    Text("Laporan terakhir").font(.callout.weight(.medium))
                    MonoBox(text: assistant.lastOpenClawReport)
                }
            }
        }
        .onAppear { hasToken = Keychain.has("openclaw"); if assistant.openClawStatus == nil { Task { await assistant.refreshOpenClaw() } } }
    }
}

struct HistoryView: View {
    @EnvironmentObject var assistant: LarasAssistant
    @State private var search = ""
    @State private var turns: [ConversationTurn] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Riwayat Percakapan", subtitle: "Percakapan mode AI internal dan OpenClaw yang disimpan di Mac ini. Percakapan ChatGPT Desktop tersimpan di akun ChatGPT Anda, bukan di sini.")
            HStack {
                TextField("Cari", text: $search).textFieldStyle(.roundedBorder).onSubmit(load)
                Button("Cari", action: load)
                Button("Hapus semua", role: .destructive) {
                    if confirmDestructive("Hapus semua riwayat percakapan?") { try? assistant.store?.deleteAllConversations(); load() }
                }
            }
            let sessions = Dictionary(grouping: turns, by: { $0.sessionID }).sorted { ($0.value.first?.date ?? .distantPast) > ($1.value.first?.date ?? .distantPast) }
            if sessions.isEmpty { Text("Belum ada riwayat.").foregroundStyle(.secondary) }
            ForEach(sessions, id: \.key) { sid, items in
                Card(nil) {
                    HStack {
                        Text(items.first.map { "\($0.date.formatted(date: .abbreviated, time: .shortened)) · \(ProviderKind(rawValue: $0.provider)?.label ?? $0.provider)" } ?? "")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { try? assistant.store?.deleteSession(sid); load() } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                    }
                    ForEach(items.sorted { $0.id < $1.id }) { t in
                        HStack(alignment: .top) {
                            Text(t.role == "user" ? "Anda" : "Laras").font(.caption.weight(.semibold)).frame(width: 44, alignment: .leading)
                            Text(t.text).font(.callout).textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: assistant.dataVersion) { _, _ in load() }
    }

    func load() { turns = (try? assistant.store?.turns(search: search)) ?? [] }
}

struct UsageView: View {
    @EnvironmentObject var assistant: LarasAssistant
    @State private var records: [UsageRecord] = []
    @State private var days = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Statistik API", subtitle: "Pemakaian token dan perkiraan biaya provider tambahan. ChatGPT Desktop Voice tidak memakai API dan tidak tercatat di sini.")
            Picker("Periode", selection: $days) {
                Text("7 hari").tag(7); Text("30 hari").tag(30); Text("365 hari").tag(365)
            }
            .pickerStyle(.segmented).frame(width: 320)
            .onChange(of: days) { _, _ in load() }
            let byProvider = Dictionary(grouping: records, by: { $0.provider })
            HStack(spacing: 14) {
                ForEach(byProvider.keys.sorted(), id: \.self) { k in
                    let rs = byProvider[k]!
                    Card(ProviderKind(rawValue: k)?.label ?? k, symbol: "chart.bar") {
                        StatRow(label: "Permintaan", value: "\(rs.count)")
                        StatRow(label: "Token input", value: "\(rs.reduce(0) { $0 + $1.inputTokens })")
                        StatRow(label: "Token output", value: "\(rs.reduce(0) { $0 + $1.outputTokens })")
                        StatRow(label: "Perkiraan biaya", value: String(format: "$%.4f", rs.reduce(0) { $0 + $1.cost }))
                    }
                }
            }
            if records.isEmpty { Text("Belum ada pemakaian API.").foregroundStyle(.secondary) }
            Card("Permintaan terakhir", symbol: "list.bullet") {
                ForEach(records.prefix(40)) { r in
                    HStack {
                        Text(r.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                        Text(r.provider).frame(width: 80, alignment: .leading)
                        Text(r.model).lineLimit(1)
                        Spacer()
                        Text("\(r.inputTokens) / \(r.outputTokens)").monospacedDigit()
                        Text(String(format: "$%.5f", r.cost)).monospacedDigit().frame(width: 80, alignment: .trailing)
                    }.font(.callout)
                }
                Button("Hapus statistik", role: .destructive) { if confirmDestructive("Hapus semua statistik API?") { try? assistant.store?.clearUsage(); load() } }
            }
            Text("Biaya hanya perkiraan dari harga yang Anda isi di halaman AI Provider; tagihan resmi ada di dasbor masing-masing penyedia.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear(perform: load)
        .onChange(of: assistant.dataVersion) { _, _ in load() }
    }

    func load() { records = (try? assistant.store?.usage(since: Date().addingTimeInterval(-Double(days) * 86400))) ?? [] }
}

@MainActor
func confirmDestructive(_ text: String) -> Bool {
    let a = NSAlert()
    a.messageText = text
    a.informativeText = "Tindakan ini tidak bisa dibatalkan."
    a.alertStyle = .warning
    a.addButton(withTitle: "Hapus")
    a.addButton(withTitle: "Batal")
    return a.runModal() == .alertFirstButtonReturn
}
