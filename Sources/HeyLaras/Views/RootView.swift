import SwiftUI
import HeyLarasCore

enum Page: String, CaseIterable, Identifiable {
    case dashboard, wakeWord, chatgpt, skydive, microphone, alwaysOn, permissions, diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .wakeWord: return "Wake Word"
        case .chatgpt: return "ChatGPT Voice"
        case .skydive: return "Skydive"
        case .microphone: return "Mikrofon"
        case .alwaysOn: return "Always On & Pintasan"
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
        case .permissions: return "lock.shield"
        case .diagnostics: return "stethoscope"
        }
    }

    var section: String {
        switch self {
        case .dashboard: return "Utama"
        case .wakeWord, .chatgpt, .skydive, .microphone, .alwaysOn: return "Pengaturan"
        case .permissions, .diagnostics: return "Sistem"
        }
    }
}

final class NavigationModel: ObservableObject {
    @Published var page: Page = .dashboard
}

struct RootView: View {
    @EnvironmentObject var engine: LarasEngine
    @EnvironmentObject var nav: NavigationModel

    private var sections: [String] { ["Utama", "Pengaturan", "Sistem"] }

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

/// Visualizer suara: batang yang bergerak mengikuti level mikrofon.
struct VoiceVisualizer: View {
    let level: Float
    let threshold: Float
    let active: Bool
    var bars = 28

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let norm = CGFloat(max(0, min(1, (level + 70) / 60)))
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<bars, id: \.self) { i in
                    let phase = sin(t * 3 + Double(i) * 0.55) * 0.5 + 0.5
                    let shape = 0.35 + 0.65 * sin(Double(i) / Double(bars - 1) * .pi)
                    let h = 6 + (active ? (norm * 52 * CGFloat(shape) * CGFloat(0.55 + 0.45 * phase)) : 2)
                    Capsule()
                        .fill(LinearGradient(colors: [Color.accentColor, Color.purple.opacity(0.85)], startPoint: .bottom, endPoint: .top))
                        .frame(width: 5, height: h)
                }
            }
            .frame(height: 64)
            .animation(.easeOut(duration: 0.12), value: level)
        }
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
