import SwiftUI
import AppKit
import Carbon

/// Jendela tiruan ChatGPT untuk uji otomatis di CI (dibuka dengan --mock-chatgpt).
/// Punya tombol Dikte (harus diabaikan) dan tombol Voice (harus ditekan).
@MainActor
enum MockChatGPT {
    static var window: NSWindow?

    static func show() {
        NSApp.setActivationPolicy(.regular)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Mock ChatGPT"
        w.contentView = NSHostingView(rootView: MockChatGPTView(state: MockState.shared))
        NSAppleEventManager.shared().setEventHandler(MockTarget.shared, andSelector: #selector(MockTarget.handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w
        NSApp.activate(ignoringOtherApps: true)
        // Menu "New Chat" seperti ChatGPT.
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let fileMenu = NSMenu(title: "File"); fileItem.submenu = fileMenu
        let nc = NSMenuItem(title: "New Chat", action: #selector(MockTarget.newChat), keyEquivalent: "n")
        nc.target = MockTarget.shared
        fileMenu.addItem(nc)
        NSApp.mainMenu = main
    }

    static func log(_ s: String) {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("mockchatgpt.log")
        let line = "\(Date()) \(s)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }
}

final class MockState: ObservableObject {
    static let shared = MockState()
    @Published var voice = false
    @Published var dictated = false
}

final class MockTarget: NSObject {
    static let shared = MockTarget()
    @objc func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue ?? ""
        MainActor.assumeIsolated {
            MockChatGPT.log("URL \(url)")
            if url.contains("new-voice-conversation") { MockState.shared.voice = true }
            if url.contains("end-voice-conversation") { MockState.shared.voice = false }
        }
    }
    @objc func newChat() { MainActor.assumeIsolated { MockChatGPT.log("NEW_CHAT") } }
}

struct MockChatGPTView: View {
    @ObservedObject var state: MockState
    var voice: Bool { state.voice }
    var dictated: Bool { state.dictated }

    var body: some View {
        VStack(spacing: 18) {
            Text(voice ? "Voice aktif" : "Siap").font(.title)
            if dictated { Text("SALAH: tombol dikte ditekan").foregroundStyle(.red) }
            HStack(spacing: 16) {
                if voice {
                    Button { MockChatGPT.log("MUTE") } label: { Image(systemName: "mic.slash") }
                        .accessibilityLabel("Mute microphone")
                    Button { state.voice = false; MockChatGPT.log("END_VOICE") } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("End voice mode")
                } else {
                    Button { state.dictated = true; MockChatGPT.log("DICTATE") } label: { Image(systemName: "mic") }
                        .accessibilityLabel("Dictate")
                    Button { state.voice = true; MockChatGPT.log("START_VOICE") } label: { Image(systemName: "waveform") }
                        .accessibilityLabel("Start voice mode")
                }
            }
        }
        .frame(width: 520, height: 360)
    }
}
