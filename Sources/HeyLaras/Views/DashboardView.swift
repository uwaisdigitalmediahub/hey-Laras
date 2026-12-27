import SwiftUI
import HeyLarasCore

struct DashboardView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var nav: NavigationModel
    @EnvironmentObject var assistant: LarasAssistant
    @State private var providerTest = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Hey Laras", subtitle: "Panggil \"Hey Laras\" dan ChatGPT Voice terbuka otomatis. Deteksi wake word berjalan lokal di Mac ini.")

            // Kartu status utama
            Card {
                HStack(alignment: .center, spacing: 22) {
                    ZStack {
                        Circle().fill(engine.state.color.opacity(0.15)).frame(width: 92, height: 92)
                        Image(systemName: engine.state.symbol).font(.system(size: 40, weight: .medium)).foregroundStyle(engine.state.color)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(engine.state.title).font(.title2.weight(.semibold))
                        Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !engine.statusDetail.isEmpty {
                            Text(engine.statusDetail).font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    VoiceVisualizer(meter: engine.meter, active: engine.isCapturing)
                        .frame(width: 190).clipped()
                }
                if let err = engine.lastError, engine.state.isError {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(err).font(.callout.weight(.medium)).foregroundStyle(.red)
                        ForEach(Array(engine.lastFailureSteps.enumerated()), id: \.offset) { i, s in
                            Text("\(i + 1). \(s)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.08)))
                }
            }

            // Tombol
            Card("Kontrol", symbol: "slider.horizontal.3") {
                let cols = [GridItem(.adaptive(minimum: 170), spacing: 10)]
                LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                    ActionButton("Test ChatGPT Voice", "waveform") { Task { await engine.startChatGPTVoice() } }
                    ActionButton("Test Skydive", "hand.point.up.left", disabled: !engine.settings.skydiveEnabled) { Task { await engine.startSkydive() } }
                    ActionButton("Test Wake Word", "ear") { nav.page = .wakeWord }
                    ActionButton("Test Microphone", "mic") { nav.page = .microphone }
                    ActionButton("Test AI Provider", "cpu") {
                        let p = engine.settings.activeProvider
                        if p == .chatgpt { nav.page = .aiProviders; return }
                        Task { providerTest = "\(p.label): " + (await assistant.testProvider(p)) }
                    }
                    if engine.isCapturing {
                        ActionButton("Stop Listening", "ear.trianglebadge.exclamationmark") { engine.stopAll() }
                    } else {
                        ActionButton("Start Listening", "ear.badge.waveform") { Task { await engine.startListening() } }
                    }
                    ActionButton(engine.state == .muted ? "Unmute Microphone" : "Mute Microphone", engine.state == .muted ? "mic" : "mic.slash") { engine.toggleMute() }
                    ActionButton("Return to Standby", "arrow.uturn.backward.circle") { engine.returnToStandby() }
                    ActionButton("Stop All Activities", "stop.circle", role: .destructive) { engine.stopAll() }
                }
            }

            if !providerTest.isEmpty { Text(providerTest).font(.caption).foregroundStyle(.secondary) }
            HStack(alignment: .top, spacing: 16) {
                Card("Status", symbol: "info.circle") {
                    StatRow(label: "Mikrofon", value: engine.isCapturing ? engine.micName : (engine.state == .conversationActive ? "Dilepas untuk ChatGPT" : "Tidak aktif"))
                    StatRow(label: "ChatGPT Desktop", value: engine.chatgptInfo.installed ? "\(engine.chatgptInfo.flavor.label) \(engine.chatgptInfo.version)" : "Tidak ditemukan",
                            color: engine.chatgptInfo.installed ? .primary : .orange)
                    StatRow(label: "Provider aktif", value: engine.settings.activeProvider.label)
                    StatRow(label: "OpenClaw", value: assistant.openClawStatus.map { $0.gatewayReachable ? "Terhubung" : ($0.cliPath != nil ? "Terpasang, gateway belum terhubung" : "Tidak terdeteksi") } ?? "Belum diperiksa")
                    StatRow(label: "Wake word", value: engine.settings.wakePhrases.map { $0 == .custom ? (engine.settings.customWakeWord.isEmpty ? "Custom" : engine.settings.customWakeWord) : $0.label }.joined(separator: ", "))
                    StatRow(label: "Pengenalan lokal", value: engine.activeLocale.isEmpty ? engine.settings.recognitionLocale : engine.activeLocale)
                    StatRow(label: "Always On", value: engine.settings.alwaysOn ? "Aktif (Mac tidak tidur)" : "Mati")
                    StatRow(label: "Mac", value: engine.isLocked ? "Terkunci" : (engine.screensAsleep ? "Layar mati" : "Terbuka"))
                    if let l = engine.lastLatency {
                        StatRow(label: "Wake word → Voice", value: String(format: "%.1f detik", l))
                    }
                }
                Card("Sumber daya", symbol: "cpu") {
                    StatRow(label: "CPU Hey Laras", value: String(format: "%.1f%%", engine.cpuPercent))
                    StatRow(label: "RAM Hey Laras", value: String(format: "%.0f MB", engine.memoryMB))
                    StatRow(label: "Token API saat standby", value: "0 (tidak ada panggilan API)")
                    StatRow(label: "Audio ke cloud sebelum aktivasi", value: "Tidak pernah")
                }
            }

            Card("Aktivitas terakhir", symbol: "clock.arrow.circlepath") {
                if engine.activity.isEmpty {
                    Text("Belum ada aktivitas.").foregroundStyle(.secondary).font(.callout)
                } else {
                    ForEach(engine.activity.prefix(12)) { a in
                        HStack(spacing: 10) {
                            Image(systemName: a.symbol).frame(width: 18).foregroundStyle(.secondary)
                            Text(formatTime(a.date)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(a.text).font(.callout)
                            Spacer()
                        }
                    }
                }
            }
        }
        .onAppear {
            engine.refreshChatGPTInfo()
            if assistant.openClawStatus == nil { Task { await assistant.refreshOpenClaw() } }
        }
    }

    var subtitle: String {
        switch engine.state {
        case .standby: return "Menunggu panggilan \"\(engine.settings.wakePhrases.first?.label ?? "Hey Laras")\"."
        case .listening: return "Ada suara, sedang dicocokkan secara lokal…"
        case .thinking: return "Menunggu jawaban \(engine.settings.activeProvider.label)…"
        case .speaking: return assistant.inConversation ? "Laras berbicara. Katakan \"selesai\" untuk mengakhiri." : "Laras berbicara."
        case .conversationActive where assistant.inConversation: return "Percakapan dengan \(engine.settings.activeProvider.label)."
        case .conversationActive: return engine.conversationVerified ? "Silakan bicara dengan ChatGPT. Laras kembali standby setelah Voice diakhiri." : "Tombol Voice sudah ditekan. Tekan Return to Standby bila selesai."
        case .paused: return "Laras sedang tidak mendengarkan. Tekan Start Listening."
        case .muted: return "Mikrofon dibisukan."
        case .error: return "Ada kendala. Langkah penyelesaian di bawah."
        default: return engine.state.title
        }
    }
}

struct ActionButton: View {
    let title: String
    let symbol: String
    var disabled = false
    var role: ButtonRole? = nil
    let action: () -> Void

    init(_ title: String, _ symbol: String, disabled: Bool = false, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.disabled = disabled; self.role = role; self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(disabled)
    }
}
