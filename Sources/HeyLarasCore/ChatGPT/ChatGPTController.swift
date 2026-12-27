import Foundation
import AppKit
import ApplicationServices

public enum ChatGPTTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case desktop, web
    public var id: String { rawValue }
    public var label: String { self == .desktop ? "ChatGPT Desktop" : "ChatGPT Web (browser)" }
}

public enum ConversationStart: String, Codable, CaseIterable, Identifiable, Sendable {
    case newChat, continueLast
    public var id: String { rawValue }
    public var label: String { self == .newChat ? "Percakapan baru" : "Lanjutkan percakapan terakhir" }
}

public struct ChatGPTConfig: Codable, Equatable, Sendable {
    public var target: ChatGPTTarget = .desktop
    public var fallbackToWeb: Bool = true
    public var bundleID: String = "com.openai.chat"
    public var start: ConversationStart = .newChat
    public var webURL: String = "https://chatgpt.com/"
    /// Kosong = browser default.
    public var browserBundleID: String = ""
    public var voiceButton = AXLabelMatcher(
        include: ["start voice mode", "voice mode", "start voice", "use voice mode", "advanced voice", "voice conversation",
                  "mulai mode suara", "mode suara", "gunakan mode suara", "percakapan suara", "mulai suara"],
        exclude: ["dictat", "dikte", "transcri", "end voice", "stop voice", "exit voice", "akhiri", "hentikan", "keluar", "settings", "pengaturan"])
    public var activeIndicator = AXLabelMatcher(
        include: ["end voice mode", "end voice", "stop voice", "exit voice", "end conversation", "mute microphone", "unmute microphone",
                  "akhiri mode suara", "akhiri suara", "hentikan mode suara", "keluar dari mode suara", "bisukan mikrofon", "nyalakan mikrofon"],
        exclude: [])
    public var endButton = AXLabelMatcher(
        include: ["end voice mode", "end voice", "exit voice", "stop voice", "end conversation",
                  "akhiri mode suara", "akhiri suara", "keluar dari mode suara", "hentikan mode suara"],
        exclude: ["mute", "bisukan"])
    public var newChatMenu = AXLabelMatcher(include: ["new chat", "obrolan baru", "chat baru", "percakapan baru"], exclude: ["window", "jendela", "temporary", "sementara"])
    /// Dipakai bila menu "New Chat" tidak ditemukan.
    public var newChatShortcut: String = "cmd+n"
    /// Metode A: deep link bawaan aplikasi ChatGPT (chatgpt://new-voice-conversation).
    /// Rute ini terdaftar di biner ChatGPT 1.2026.183 tetapi belum didokumentasikan OpenAI,
    /// jadi hasilnya selalu diverifikasi; bila tidak terbukti aktif, Laras memakai tombol Voice (metode B).
    public var useDeepLink: Bool = true
    public var deepLinkNewVoice: String = "chatgpt://new-voice-conversation"
    public var deepLinkEndVoice: String = "chatgpt://end-voice-conversation"
    public var launchTimeout: Double = 15
    public var findTimeout: Double = 8
    public var verifyTimeout: Double = 6
    public init() {}
}

public enum VoiceStartOutcome: Equatable, Sendable {
    /// Tombol Voice ditekan dan tanda percakapan aktif terlihat.
    case verified(method: String)
    /// Tombol ditekan, tetapi tanda aktif tidak terlihat. Tidak dianggap pasti berhasil.
    case pressedUnverified(method: String)
    /// Percakapan suara sudah berjalan; tidak membuka yang kedua.
    case alreadyActive
    case failed(reason: String, steps: [String])

    public var isSuccess: Bool {
        switch self { case .verified, .alreadyActive: return true; default: return false }
    }
}

/// Membuka ChatGPT dan menyalakan Voice Conversation lewat Accessibility API.
/// Tidak memakai koordinat layar statis; tombol dicari dari labelnya.
@MainActor
public final class ChatGPTController {
    public var config: ChatGPTConfig
    public private(set) var lastMethod = ""
    public private(set) var currentPid: pid_t?
    public private(set) var currentTarget: ChatGPTTarget = .desktop
    /// Dipanggil sesaat sebelum tombol Voice dicari dan ditekan.
    public var onConnecting: (() -> Void)?

    public init(config: ChatGPTConfig) { self.config = config }

    // MARK: Informasi

    public struct Installation: Sendable {
        public let installed: Bool
        public let path: String
        public let version: String
        public let running: Bool
        public let urlSchemes: [String]
    }

    public func installation() -> Installation {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: config.bundleID) else {
            return Installation(installed: false, path: "", version: "", running: false, urlSchemes: [])
        }
        let bundle = Bundle(url: url)
        let v = (bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?"
        let b = (bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? ""
        var schemes: [String] = []
        if let types = bundle?.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] {
            for t in types { schemes += (t["CFBundleURLSchemes"] as? [String]) ?? [] }
        }
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: config.bundleID).isEmpty
        return Installation(installed: true, path: url.path, version: b.isEmpty ? v : "\(v) (\(b))", running: running, urlSchemes: schemes)
    }

    public var runningApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: config.bundleID).first
    }

    // MARK: Mulai Voice

    public func startVoice(forceTarget: ChatGPTTarget? = nil) async -> VoiceStartOutcome {
        guard AXPermission.isTrusted else {
            return .failed(reason: "Izin Aksesibilitas untuk Hey Laras belum diberikan, jadi tombol Voice di ChatGPT tidak bisa ditekan.",
                           steps: ["Buka Pengaturan Sistem > Privasi & Keamanan > Aksesibilitas.",
                                   "Nyalakan Hey Laras. Kalau sudah ada tapi tetap gagal, hapus (−) lalu tambahkan lagi (+).",
                                   "Tekan Test ChatGPT Voice lagi."])
        }
        let target = forceTarget ?? config.target
        if target == .desktop {
            let r = await startDesktop()
            if case .failed(let reason, let steps) = r, config.fallbackToWeb, forceTarget == nil {
                LarasLog.shared.warn("chatgpt", "Desktop gagal (\(reason)); mencoba ChatGPT Web")
                let w = await startWeb()
                if case .failed(let wr, let ws) = w {
                    return .failed(reason: "ChatGPT Desktop: \(reason)\nChatGPT Web: \(wr)", steps: steps + ws)
                }
                return w
            }
            return r
        }
        return await startWeb()
    }

    private func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

    private func startDesktop() async -> VoiceStartOutcome {
        currentTarget = .desktop
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: config.bundleID) else {
            return .failed(reason: "Aplikasi ChatGPT Desktop (\(config.bundleID)) tidak ditemukan di Mac ini.",
                           steps: ["Pasang ChatGPT untuk macOS dari situs resmi OpenAI dan login.", "Atau pilih ChatGPT Web di halaman ChatGPT Voice."])
        }
        let wasRunning = runningApp != nil
        let app: NSRunningApplication
        if let r = runningApp {
            app = r
            app.activate(options: [.activateAllWindows])
        } else {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            do {
                app = try await NSWorkspace.shared.openApplication(at: appURL, configuration: cfg)
            } catch {
                return .failed(reason: "ChatGPT tidak bisa dibuka: \(error.localizedDescription)", steps: ["Coba buka ChatGPT secara manual sekali, lalu ulangi."])
            }
        }
        currentPid = app.processIdentifier
        let ax = AXNode.application(pid: app.processIdentifier)

        // Tunggu jendela siap.
        let deadline = Date().addingTimeInterval(config.launchTimeout)
        var hasWindow = false
        while Date() < deadline {
            if !ax.windows.isEmpty { hasWindow = true; break }
            if wasRunning {
                // Aplikasi berjalan tanpa jendela: minta jendela utama.
                app.activate(options: [.activateAllWindows])
                _ = KeyShortcut.parse("cmd+0")?.post(toPid: app.processIdentifier)
            }
            await sleep(0.4)
        }
        guard hasWindow else {
            return .failed(reason: "Jendela ChatGPT tidak muncul dalam \(Int(config.launchTimeout)) detik.",
                           steps: ["Pastikan ChatGPT sudah login dan tidak menampilkan layar pembaruan.", "Buka jendela ChatGPT sekali secara manual."])
        }
        app.activate(options: [.activateAllWindows])
        await sleep(0.3)

        if voiceActive(in: ax) {
            lastMethod = "desktop"
            return .alreadyActive
        }

        var newChatDone = false
        if config.useDeepLink, config.start == .newChat, let link = URL(string: config.deepLinkNewVoice), link.scheme == "chatgpt" {
            onConnecting?()
            let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
            if (try? await NSWorkspace.shared.open([link], withApplicationAt: appURL, configuration: cfg)) != nil {
                LarasLog.shared.info("chatgpt", "Metode A: membuka \(config.deepLinkNewVoice)")
                let deadline = Date().addingTimeInterval(config.verifyTimeout)
                while Date() < deadline {
                    await sleep(0.5)
                    if voiceActive(in: ax) {
                        lastMethod = "ChatGPT Desktop (deep link)"
                        return .verified(method: lastMethod)
                    }
                }
                LarasLog.shared.warn("chatgpt", "Deep link tidak terbukti menyalakan Voice; memakai tombol Voice (metode B)")
                newChatDone = true
            }
        }

        if config.start == .newChat && !newChatDone {
            if !pressMenu(in: ax, matcher: config.newChatMenu) {
                _ = KeyShortcut.parse(config.newChatShortcut)?.post(toPid: app.processIdentifier)
            }
            await sleep(0.8)
        }

        return await pressVoice(ax: ax, pid: app.processIdentifier, methodName: "ChatGPT Desktop (Aksesibilitas)")
    }

    private func pressVoice(ax: AXNode, pid: pid_t, methodName: String) async -> VoiceStartOutcome {
        onConnecting?()
        let deadline = Date().addingTimeInterval(config.findTimeout)
        var chosen: AXCandidate?
        while Date() < deadline {
            let roots = ax.windows.isEmpty ? [ax] : ax.windows
            var all: [AXCandidate] = []
            for w in roots { all += AXFinder.candidates(in: w, matcher: config.voiceButton) }
            chosen = all.first { $0.node.isEnabled && ($0.node.actions.contains(kAXPressAction) || $0.node.frame != nil) }
            if chosen != nil { break }
            await sleep(0.4)
        }
        guard let c = chosen else {
            return .failed(reason: "Tombol Voice Conversation tidak ditemukan di jendela ChatGPT.",
                           steps: ["Pastikan akun ChatGPT sudah login dan fitur Voice tersedia di versi ini.",
                                   "Buka Diagnostik > Pindai UI ChatGPT untuk melihat label tombol, lalu sesuaikan pola label di halaman ChatGPT Voice."])
        }
        LarasLog.shared.info("chatgpt", "Menekan tombol: \(c.role) '\(c.label)'")
        var pressed = false
        if c.node.actions.contains(kAXPressAction) {
            pressed = c.node.perform(kAXPressAction) == .success
        }
        if !pressed, let f = c.node.frame, f.width > 0 {
            // Cadangan: klik di tengah tombol sesuai posisinya saat ini (bukan koordinat statis).
            pressed = Self.click(at: CGPoint(x: f.midX, y: f.midY))
        }
        guard pressed else {
            return .failed(reason: "Tombol Voice ditemukan tetapi tidak bisa ditekan.", steps: ["Coba klik tombol Voice manual sekali; cek izin Aksesibilitas."])
        }
        lastMethod = methodName
        // Verifikasi.
        let vDeadline = Date().addingTimeInterval(config.verifyTimeout)
        while Date() < vDeadline {
            await sleep(0.5)
            if voiceActive(in: ax) { return .verified(method: methodName) }
        }
        return .pressedUnverified(method: methodName)
    }

    private func startWeb() async -> VoiceStartOutcome {
        currentTarget = .web
        guard let url = URL(string: config.webURL), url.scheme == "https" else {
            return .failed(reason: "Alamat ChatGPT Web tidak valid.", steps: ["Isi https://chatgpt.com/ di pengaturan."])
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        var browserURL: URL?
        if !config.browserBundleID.isEmpty {
            browserURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: config.browserBundleID)
        }
        if browserURL == nil { browserURL = NSWorkspace.shared.urlForApplication(toOpen: url) }
        guard let bURL = browserURL else {
            return .failed(reason: "Tidak ada browser untuk membuka ChatGPT Web.", steps: ["Pasang Safari atau Chrome."])
        }
        let app: NSRunningApplication
        do {
            app = try await NSWorkspace.shared.open([url], withApplicationAt: bURL, configuration: cfg)
        } catch {
            return .failed(reason: "Browser tidak bisa membuka ChatGPT: \(error.localizedDescription)", steps: [])
        }
        currentPid = app.processIdentifier
        let ax = AXNode.application(pid: app.processIdentifier)
        // Browser berbasis Chromium baru membuka pohon aksesibilitas halaman web bila diminta.
        ax.setBool("AXManualAccessibility", true)
        ax.setBool("AXEnhancedUserInterface", true)
        await sleep(2.5)
        let saved = config.findTimeout
        config.findTimeout = max(saved, 15)
        defer { config.findTimeout = saved }
        let r = await pressVoice(ax: ax, pid: app.processIdentifier, methodName: "ChatGPT Web (\(bURL.deletingPathExtension().lastPathComponent))")
        if case .failed(let reason, var steps) = r {
            steps.insert("Pastikan sudah login di chatgpt.com pada browser ini, dan izinkan mikrofon saat browser meminta.", at: 0)
            return .failed(reason: reason, steps: steps)
        }
        return r
    }

    // MARK: Status percakapan

    private func voiceActive(in ax: AXNode) -> Bool {
        let roots = ax.windows.isEmpty ? [ax] : ax.windows
        for w in roots where !AXFinder.candidates(in: w, matcher: config.activeIndicator, maxNodes: 4000).isEmpty { return true }
        return false
    }

    /// true = percakapan suara terlihat aktif, false = tidak aktif, nil = tidak bisa dipastikan.
    public func isVoiceActive() -> Bool? {
        guard AXPermission.isTrusted, let pid = currentPid else { return nil }
        guard NSRunningApplication(processIdentifier: pid) != nil else { return false }
        return voiceActive(in: AXNode.application(pid: pid))
    }

    public var isTargetRunning: Bool {
        guard let pid = currentPid else { return false }
        return NSRunningApplication(processIdentifier: pid).map { !$0.isTerminated } ?? false
    }

    /// Menekan tombol akhiri Voice bila ada.
    @discardableResult
    public func endVoice() -> Bool {
        guard AXPermission.isTrusted, let pid = currentPid else { return false }
        let ax = AXNode.application(pid: pid)
        for w in ax.windows {
            if let c = AXFinder.candidates(in: w, matcher: config.endButton).first(where: { $0.node.actions.contains(kAXPressAction) }) {
                return c.node.perform(kAXPressAction) == .success
            }
        }
        // Cadangan: deep link akhiri Voice (hanya ChatGPT Desktop).
        if currentTarget == .desktop, config.useDeepLink, let link = URL(string: config.deepLinkEndVoice), link.scheme == "chatgpt",
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: config.bundleID) {
            let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = false
            NSWorkspace.shared.open([link], withApplicationAt: appURL, configuration: cfg, completionHandler: nil)
            LarasLog.shared.info("chatgpt", "Mengakhiri Voice lewat \(config.deepLinkEndVoice)")
            return true
        }
        return false
    }

    // MARK: Pembantu

    private func pressMenu(in ax: AXNode, matcher: AXLabelMatcher) -> Bool {
        guard let bar = ax.menuBar else { return false }
        var found: AXNode?
        bar.walk(maxDepth: 6, maxNodes: 1500, skipMenuBar: false) { n, _ in
            if n.role == kAXMenuItemRole, n.isEnabled, matcher.score(n.title) > 0 { found = n; return false }
            return true
        }
        guard let item = found else { return false }
        return item.perform(kAXPressAction) == .success
    }

    public static func click(at p: CGPoint) -> Bool {
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left) else { return false }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    /// Ringkasan pohon UI ChatGPT untuk diagnostik.
    public func scanUI() -> String {
        guard AXPermission.isTrusted else { return "Izin Aksesibilitas belum diberikan." }
        guard let app = runningApp else { return "ChatGPT Desktop tidak sedang berjalan. Buka dulu, lalu pindai lagi." }
        let ax = AXNode.application(pid: app.processIdentifier)
        var out = "ChatGPT pid \(app.processIdentifier)\n"
        if let bar = ax.menuBar { out += "== Menu ==\n" + AXFinder.dump(bar, maxNodes: 1200) + "\n" }
        for (i, w) in ax.windows.enumerated() {
            out += "== Jendela \(i + 1): \(w.title) ==\n" + AXFinder.dump(w) + "\n"
        }
        let voice = ax.windows.flatMap { AXFinder.candidates(in: $0, matcher: config.voiceButton) }
        out += "\n== Kandidat tombol Voice ==\n" + (voice.isEmpty ? "(tidak ada)" : voice.prefix(5).map { "\($0.score) \($0.role): \($0.label)" }.joined(separator: "\n"))
        let active = ax.windows.flatMap { AXFinder.candidates(in: $0, matcher: config.activeIndicator) }
        out += "\n== Tanda Voice aktif ==\n" + (active.isEmpty ? "(tidak ada)" : active.prefix(5).map { "\($0.role): \($0.label)" }.joined(separator: "\n"))
        return out
    }

    // MARK: Skydive

    /// Menyalakan Skydive dengan pintasan yang diatur pengguna, atau dengan
    /// item "Skydive" di sidebar ChatGPT. Tidak dipakai kecuali diminta.
    public func startSkydive(shortcut: String, sidebarLabel: AXLabelMatcher) async -> VoiceStartOutcome {
        guard AXPermission.isTrusted else {
            return .failed(reason: "Izin Aksesibilitas belum diberikan.", steps: ["Nyalakan Hey Laras di Pengaturan Sistem > Privasi & Keamanan > Aksesibilitas."])
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: config.bundleID) else {
            return .failed(reason: "ChatGPT Desktop tidak ditemukan.", steps: ["Skydive hanya ada di aplikasi ChatGPT untuk Mac."])
        }
        if runningApp == nil {
            let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: cfg)
            await sleep(3)
        }
        if let sc = KeyShortcut.parse(shortcut), !shortcut.isEmpty {
            // Pintasan Skydive bersifat global, dikirim ke sistem.
            if sc.post() {
                lastMethod = "Skydive (pintasan \(shortcut))"
                return .pressedUnverified(method: lastMethod)
            }
        }
        guard let app = runningApp else { return .failed(reason: "ChatGPT tidak berjalan.", steps: []) }
        app.activate(options: [.activateAllWindows])
        await sleep(0.6)
        let ax = AXNode.application(pid: app.processIdentifier)
        for w in ax.windows {
            if let c = AXFinder.candidates(in: w, matcher: sidebarLabel).first(where: { $0.node.isEnabled }) {
                if c.node.perform(kAXPressAction) == .success || (c.node.frame.map { Self.click(at: CGPoint(x: $0.midX, y: $0.midY)) } ?? false) {
                    lastMethod = "Skydive (sidebar)"
                    return .pressedUnverified(method: lastMethod)
                }
            }
        }
        return .failed(reason: "Skydive tidak ditemukan. Skydive hanya tersedia untuk akun ChatGPT Pro atau Business (kursi Premium) dan masih diluncurkan bertahap.",
                       steps: ["Cek apakah ada menu Skydive di bawah sidebar ChatGPT.", "Isi pintasan Skydive Anda di halaman Skydive (default dari OpenAI: Control + Space)."])
    }
}
