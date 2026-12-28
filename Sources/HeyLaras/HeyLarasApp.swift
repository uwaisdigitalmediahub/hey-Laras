import SwiftUI
import AppKit
import HeyLarasCore

@main
struct HeyLarasApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject var engine = AppModel.shared.engine

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent()
                .environmentObject(engine)
                .environmentObject(AppModel.shared.assistant)
        } label: {
            Image(systemName: engine.state.symbol)
                .accessibilityLabel("Hey Laras: \(engine.state.title)")
        }
        .menuBarExtraStyle(.menu)
    }
}

/// Pemegang objek bersama: mesin Laras dan jendela dashboard.
@MainActor
final class AppModel: NSObject, NSWindowDelegate {
    static let shared = AppModel()
    let engine = LarasEngine()
    let nav = NavigationModel()
    let assistant: LarasAssistant
    private(set) var window: NSWindow?

    override init() {
        assistant = LarasAssistant(engine: engine)
        super.init()
        assistant.attach()
        assistant.confirm = { title, detail in
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = title
            a.informativeText = detail
            a.alertStyle = .warning
            a.addButton(withTitle: "Setuju")
            a.addButton(withTitle: "Batal")
            return a.runModal() == .alertFirstButtonReturn
        }
    }

    func showWindow(page: Page? = nil) {
        if let page { nav.page = page }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Hey Laras"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 900, height: 600)
            w.contentView = NSHostingView(rootView: RootView().environmentObject(engine).environmentObject(nav).environmentObject(assistant))
            w.center()
            w.setFrameAutosaveName("HeyLarasMain")
            w.delegate = self
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // Kembali menjadi aplikasi menu bar saja.
        NSApp.setActivationPolicy(.accessory)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            let args = CommandLine.arguments
            let model = AppModel.shared
            if let i = args.firstIndex(of: "--mock-chatgpt") {
                _ = i
                MockChatGPT.show(unified: args.contains("--mock-unified"))
                return
            }
            if let i = args.firstIndex(of: "--tour"), i + 1 < args.count {
                model.engine.safeMode = true
                model.engine.start()
                Tour.run(outputDir: URL(fileURLWithPath: args[i + 1]))
                return
            }
            if let i = args.firstIndex(of: "--selftest-wake"), i + 2 < args.count {
                model.engine.safeMode = true
                SelfTests.runWake(audioDir: URL(fileURLWithPath: args[i + 1]), output: URL(fileURLWithPath: args[i + 2]))
                return
            }
            if let i = args.firstIndex(of: "--ax-selftest"), i + 2 < args.count {
                model.engine.safeMode = true
                SelfTests.runAX(bundleID: args[i + 1], output: URL(fileURLWithPath: args[i + 2]), deepLink: !args.contains("--no-deeplink"),
                                unifiedBehavior: args.contains("--unified"),
                                selection: args.contains("--auto") ? .auto : .custom,
                                background: args.contains("--background"))
                return
            }
            let safe = args.contains("--safe-mode")
            model.engine.safeMode = safe
            NSApp.setActivationPolicy(.accessory)
            model.engine.start()
            if !model.engine.settings.onboardingDone || args.contains("--show-dashboard") {
                model.showWindow(page: .dashboard)
            }
            // Uji CI: tulis laporan diagnostik setelah N detik.
            if let i = args.firstIndex(of: "--report-after"), i + 2 < args.count, let secs = Double(args[i + 1]) {
                let out = URL(fileURLWithPath: args[i + 2])
                DispatchQueue.main.asyncAfter(deadline: .now() + secs) {
                    MainActor.assumeIsolated {
                        try? model.engine.diagnosticsReport().write(to: out, atomically: true, encoding: .utf8)
                    }
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { AppModel.shared.showWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
