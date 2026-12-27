import SwiftUI
import HeyLarasCore

struct MenuBarContent: View {
    @EnvironmentObject var engine: LarasEngine

    var body: some View {
        Text("Laras: \(engine.state.title)")
        if let e = engine.lastError, engine.state.isError {
            Text(e).lineLimit(2)
        }
        Divider()
        Button("Mulai ChatGPT Voice") { Task { await engine.execute(.chatGPTVoice) } }
            .keyboardShortcut("l", modifiers: [.command, .option])
        Button("Mulai Skydive") { Task { await engine.startSkydive() } }
            .disabled(!engine.settings.skydiveEnabled)
        Divider()
        if engine.isCapturing {
            Button("Berhenti Mendengarkan") { engine.stopAll() }
        } else {
            Button("Mulai Mendengarkan") { Task { await engine.startListening() } }
        }
        Button(engine.state == .muted ? "Nyalakan Mikrofon" : "Bisukan Mikrofon") { engine.toggleMute() }
        Toggle("Always On (cegah Mac tidur)", isOn: $engine.settings.alwaysOn)
        Button("Kembali ke Standby") { engine.returnToStandby() }
        Divider()
        Button("Buka Dashboard") { AppModel.shared.showWindow(page: .dashboard) }
        Button("Pengaturan…") { AppModel.shared.showWindow(page: .wakeWord) }
            .keyboardShortcut(",", modifiers: .command)
        Divider()
        Button("Keluar dari Hey Laras") { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}
