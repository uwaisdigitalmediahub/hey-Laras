import SwiftUI
import HeyLarasCore

enum Page: String, CaseIterable, Identifiable {
    case dashboard, wakeWord, chatgpt, skydive, microphone, voice, alwaysOn
    case aiProviders, openclaw, memory, skills, automation
    case permissions, history, usage, diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .wakeWord: return "Wake Word"
        case .chatgpt: return "ChatGPT Voice"
        case .skydive: return "Skydive"
        case .microphone: return "Mikrofon"
        case .alwaysOn: return "Always On & Pintasan"
        case .voice: return "Suara"
        case .aiProviders: return "AI Provider"
        case .openclaw: return "OpenClaw"
        case .memory: return "Memori"
        case .skills: return "Skill"
        case .automation: return "Otomatisasi"
        case .history: return "Riwayat Percakapan"
        case .usage: return "Statistik API"
        case .permissions: return "Izin macOS"
        case .diagnostics: return "Diagnostik"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.50percent"
        case .wakeWord: return "ear"
        case .chatgpt: return "bubble.left.and.bubble.right"
        case .skydive: return "hand.point.up.left"
        case .microphone: return "mic"
        case .alwaysOn: return "bolt.circle"
        case .voice: return "speaker.wave.2"
        case .aiProviders: return "cpu"
        case .openclaw: return "pawprint"
        case .memory: return "brain"
        case .skills: return "wand.and.stars"
        case .automation: return "gearshape.2"
        case .history: return "text.bubble"
        case .usage: return "chart.bar"
        case .permissions: return "lock.shield"
        case .diagnostics: return "stethoscope"
        }
    }

    var section: String {
        switch self {
        case .dashboard: return "Utama"
        case .wakeWord, .chatgpt, .skydive, .microphone, .voice, .alwaysOn: return "Pengaturan"
        case .aiProviders, .openclaw, .memory, .skills, .automation: return "AI & Otomatisasi"
        case .permissions, .history, .usage, .diagnostics: return "Sistem"
        }
    }
}

final class NavigationModel: ObservableObject {
    @Published var page: Page = .dashboard
}

struct RootView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var nav: NavigationModel

    private var sections: [String] { ["Utama", "Pengaturan", "AI & Otomatisasi", "Sistem"] }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { nav.page }, set: { if let p = $0 { nav.page = p } })) {
                ForEach(sections, id: \.self) { sec in
                    Section(sec) {
                        ForEach(Page.allCases.filter { $0.section == sec }) { p in
                            Label(p.title, systemImage: p.symbol).tag(p)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .safeAreaInset(edge: .bottom) {
                StatusPill().padding(10)
            }
        } detail: {
            ScrollView {
                detail
                    .frame(maxWidth: 860, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    @ViewBuilder var detail: some View {
        switch nav.page {
        case .dashboard: DashboardView()
        case .wakeWord: WakeWordView()
        case .chatgpt: ChatGPTView()
        case .skydive: SkydiveView()
        case .microphone: MicrophoneView()
        case .alwaysOn: AlwaysOnView()
        case .voice: VoiceSettingsView()
        case .aiProviders: AIProviderView()
        case .openclaw: OpenClawView()
        case .memory: MemoryView()
        case .skills: SkillView()
        case .automation: AutomationView()
        case .history: HistoryView()
        case .usage: UsageView()
        case .permissions: PermissionsView()
        case .diagnostics: DiagnosticsView()
        }
    }
}

// MARK: - Komponen bersama

struct PageHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 28, weight: .semibold, design: .rounded))
            Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 8)
    }
}

struct Card<Content: View>: View {
    let title: String?
    var symbol: String? = nil
    @ViewBuilder var content: Content

    init(_ title: String? = nil, symbol: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.symbol = symbol; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 8) {
                    if let symbol { Image(systemName: symbol).foregroundStyle(.tint) }
                    Text(title).font(.headline)
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

struct StatusPill: View {
    @EnvironmentObject var engine: LarasEngine
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(engine.state.color).frame(width: 9, height: 9)
            Text(engine.state.title).font(.caption.weight(.medium))
            Spacer()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Capsule().fill(.quaternary.opacity(0.6)))
    }
}

struct StatRow: View {
    let label: String
    let value: String
    var color: Color = .primary
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).foregroundStyle(color).multilineTextAlignment(.trailing)
        }
        .font(.callout)
    }
}

struct PermissionBadge: View {
    let state: PermissionState
    var body: some View {
        Text(state.rawValue)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(state == .granted ? Color.green.opacity(0.18) : Color.orange.opacity(0.18)))
            .foregroundStyle(state == .granted ? Color.green : Color.orange)
    }
}

/// Visualizer suara: batang dari riwayat level mikrofon (diperbarui ~10x/detik, hanya saat terlihat).
struct VoiceVisualizer: View {
    @ObservedObject var meter: LevelMeter
    let active: Bool
    var bars = 22

    var body: some View {
        let hist = Array(meter.history.suffix(bars))
        HStack(alignment: .center, spacing: 4) {
            ForEach(0..<bars, id: \.self) { i in
                let lv = i < hist.count ? hist[i] : -120
                let norm = CGFloat(max(0, min(1, (lv + 70) / 55)))
                let shape = 0.45 + 0.55 * sin(Double(i) / Double(max(bars - 1, 1)) * .pi)
                let h = active ? 6 + norm * 52 * CGFloat(shape) : 4
                Capsule()
                    .fill(LinearGradient(colors: [Color.accentColor, Color.purple.opacity(0.85)], startPoint: .bottom, endPoint: .top))
                    .frame(width: 5, height: h)
            }
        }
        .frame(height: 64)
        .animation(.easeOut(duration: 0.1), value: meter.level)
        .onAppear { meter.visibleViews += 1 }
        .onDisappear { meter.visibleViews = max(0, meter.visibleViews - 1) }
    }
}

struct MeterReadout: View {
    @ObservedObject var meter: LevelMeter
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LevelBar(level: meter.level, threshold: meter.threshold)
            Text(String(format: "Level %.0f dBFS · ambang suara %.0f dBFS", meter.level, meter.threshold))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .onAppear { meter.visibleViews += 1 }
        .onDisappear { meter.visibleViews = max(0, meter.visibleViews - 1) }
    }
}

extension LarasState {
    var color: Color {
        switch self {
        case .standby: return .green
        case .listening, .wakeWordDetected: return .blue
        case .launching, .connecting, .thinking, .executing: return .orange
        case .conversationActive, .speaking: return .purple
        case .conversationEnded: return .teal
        case .muted, .paused: return .gray
        case .error: return .red
        }
    }
}

func formatTime(_ d: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    return f.string(from: d)
}
