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

/// Aplikasi ChatGPT desktop yang dipakai.
/// Sejak Juli 2026 OpenAI memakai aplikasi ChatGPT baru (gabungan Chat, Work, dan Codex,
/// bundle id com.openai.codex). Aplikasi lama kini bernama ChatGPT Classic (com.openai.chat)
/// dan menurut OpenAI berhenti pada 30 Januari 2027.
public enum ChatGPTAppSelection: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto, unified, classic, custom
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .auto: return "Otomatis (utamakan ChatGPT baru)"
        case .unified: return "ChatGPT baru (com.openai.codex)"
        case .classic: return "ChatGPT Classic (com.openai.chat)"
        case .custom: return "Bundle ID lain"
        }
    }
}

public enum ChatGPTFlavor: String, Codable, Sendable {
    case unified, classic, custom
    public var label: String {
        switch self {
        case .unified: return "ChatGPT baru"
        case .classic: return "ChatGPT Classic"
        case .custom: return "Aplikasi pilihan"
        }
    }
}

public struct ChatGPTConfig: Codable, Equatable, Sendable {
    public static let unifiedBundleID = "com.openai.codex"
    public static let classicBundleID = "com.openai.chat"
    public var target: ChatGPTTarget = .desktop
    public var appSelection: ChatGPTAppSelection = .auto
    public var fallbackToWeb: Bool = true
    /// Hanya dipakai bila appSelection = .custom.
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
    /// ChatGPT baru: pintasan bawaan perintah "Start voice mode" (composer.startVoiceMode)
    /// di aplikasi 26.1218 adalah Control+Shift+V dan hanya berlaku saat jendela ChatGPT aktif.
    /// Bisa diganti bila pengguna mengubahnya di pengaturan ChatGPT.
    public var unifiedVoiceShortcut: String = "ctrl+shift+v"
    /// ChatGPT baru berbasis Electron, jadi label tombolnya berbeda dari ChatGPT Classic.
    public var unifiedVoiceButton = AXLabelMatcher(
        include: ["start voice mode", "start voice chat", "new voice chat", "start voice", "voice mode", "voice chat", "realtime voice",
                  "mulai mode suara", "mulai obrolan suara", "obrolan suara baru", "mode suara", "obrolan suara", "percakapan suara"],
        exclude: ["dictat", "dikte", "transcri", "end", "stop", "exit", "akhiri", "hentikan", "keluar", "settings", "pengaturan", "mute", "bisu", "history", "riwayat"])
    public var unifiedActiveIndicator = AXLabelMatcher(
        include: ["end call", "end voice", "end voice chat", "stop voice", "exit voice", "mute microphone", "unmute microphone", "mute output",
                  "akhiri panggilan", "akhiri obrolan suara", "akhiri suara", "bisukan mikrofon", "nyalakan mikrofon"],
        exclude: [])
    public var unifiedEndButton = AXLabelMatcher(
        include: ["end call", "end voice chat", "end voice", "stop voice", "exit voice", "akhiri panggilan", "akhiri obrolan suara", "akhiri suara"],
        exclude: ["mute", "bisukan"])
    public var unifiedNewChatMenu = AXLabelMatcher(include: ["new chat", "obrolan baru", "chat baru", "percakapan baru"],
                                                   exclude: ["window", "jendela", "temporary", "sementara", "project", "proyek"])
    /// Untuk uji: aplikasi dengan bundle id lain diperlakukan seperti ChatGPT baru.
    public var customBehavesLikeUnified: Bool = false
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
        public var bundleID: String = ""
        public var flavor: ChatGPTFlavor = .unified
        /// Semua aplikasi ChatGPT yang ditemukan, untuk diagnostik.
        public var found: [String] = []
        /// Lokasi yang diperiksa bila tidak ada yang ditemukan.
        public var searched: [String] = []
        public static let none = Installation(installed: false, path: "", version: "", running: false, urlSchemes: [])
    }

    public struct FoundApp: Sendable, Equatable {
        public let url: URL
        public let bundleID: String
        public let flavor: ChatGPTFlavor
        public let version: String
    }

    static let searchFolders: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/Applications", "\(home)/Applications", "/Applications/Setapp", "/Applications/Utilities"]
    }()

    /// Mencari salinan aplikasi dengan bundle id tertentu: Launch Services dulu,
    /// lalu folder Applications. Salinan di Tempat Sampah atau di DMG yang masih terpasang diabaikan.
    static func locate(bundleID: String) -> [URL] {
        var urls: [URL] = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID)
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { urls.insert(u, at: 0) }
        let fm = FileManager.default
        for folder in searchFolders {
            guard let items = try? fm.contentsOfDirectory(atPath: folder) else { continue }
            for item in items where item.hasSuffix(".app") {
                let url = URL(fileURLWithPath: folder).appendingPathComponent(item)
                if Bundle(url: url)?.bundleIdentifier == bundleID { urls.append(url) }
            }
        }
        var seen = Set<String>()
        let usable = urls.filter { u in
            let p = u.standardizedFileURL.path
            guard !p.contains("/.Trash/"), !p.hasPrefix("/Volumes/"), !p.contains("/AppTranslocation/"),
                  fm.fileExists(atPath: p), seen.insert(p).inserted else { return false }
            return true
        }
        // /Applications lebih dulu.
        return usable.sorted { a, b in
            let ra = a.path.hasPrefix("/Applications/") ? 0 : 1, rb = b.path.hasPrefix("/Applications/") ? 0 : 1
            return ra < rb
        }
    }

    private static func version(of url: URL) -> String {
        let bundle = Bundle(url: url)
        let v = (bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?"
        let b = (bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? ""
        return b.isEmpty ? v : "\(v) (\(b))"
    }

    /// Semua aplikasi ChatGPT yang relevan di Mac ini, urut sesuai pilihan pengguna.
    public func candidates() -> [FoundApp] {
        let wanted: [(String, ChatGPTFlavor)]
        switch config.appSelection {
        case .auto: wanted = [(ChatGPTConfig.unifiedBundleID, .unified), (ChatGPTConfig.classicBundleID, .classic)]
        case .unified: wanted = [(ChatGPTConfig.unifiedBundleID, .unified)]
        case .classic: wanted = [(ChatGPTConfig.classicBundleID, .classic)]
        case .custom:
            let id = config.bundleID.trimmingCharacters(in: .whitespaces)
            let flavor: ChatGPTFlavor = id == ChatGPTConfig.unifiedBundleID ? .unified : (id == ChatGPTConfig.classicBundleID ? .classic : .custom)
            wanted = id.isEmpty ? [] : [(id, flavor)]
        }
        var out: [FoundApp] = []
        for (id, flavor) in wanted {
            for u in Self.locate(bundleID: id) { out.append(FoundApp(url: u, bundleID: id, flavor: flavor, version: Self.version(of: u))) }
        }
        return out
    }

    /// Aplikasi yang akan dipakai. Bila salah satu sedang berjalan, itu yang dipilih.
    public func resolvedApp() -> FoundApp? {
        let all = candidates()
        for c in all where !NSRunningApplication.runningApplications(withBundleIdentifier: c.bundleID).isEmpty {
            // Hanya pilih yang berjalan bila jenisnya sama urutannya dengan yang pertama (tidak menimpa pilihan pengguna).
            if c.flavor == all.first?.flavor { return c }
        }
        return all.first
    }

    public func installation() -> Installation {
        let all = candidates()
        guard let app = resolvedApp() else {
            var i = Installation.none
            i.searched = ["Launch Services: " + (config.appSelection == .custom ? config.bundleID : "com.openai.codex, com.openai.chat")] + Self.searchFolders
            return i
        }
        var schemes: [String] = []
        if let types = Bundle(url: app.url)?.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] {
            for t in types { schemes += (t["CFBundleURLSchemes"] as? [String]) ?? [] }
        }
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
        var i = Installation(installed: true, path: app.url.path, version: app.version, running: running, urlSchemes: schemes)
        i.bundleID = app.bundleID
        i.flavor = app.flavor
        i.found = all.map { "\($0.flavor.label) \($0.version) di \($0.url.path)" }
        return i
    }

    /// Bundle id aplikasi yang sedang dipakai (untuk pencarian proses).
    public var activeBundleID: String { resolvedApp()?.bundleID ?? (config.appSelection == .custom ? config.bundleID : ChatGPTConfig.unifiedBundleID) }

    public var runningApp: NSRunningApplication? {
        for c in candidates() {
            if let r = NSRunningApplication.runningApplications(withBundleIdentifier: c.bundleID).first { return r }
        }
        return nil
    }

    private var currentFlavor: ChatGPTFlavor = .unified

    private var webMode = false
    private func union(_ a: AXLabelMatcher, _ b: AXLabelMatcher) -> AXLabelMatcher {
        AXLabelMatcher(include: a.include + b.include.filter { !a.include.contains($0) }, exclude: a.exclude + b.exclude.filter { !a.exclude.contains($0) })
    }
    private var voiceMatcher: AXLabelMatcher {
        if webMode { return union(config.voiceButton, config.unifiedVoiceButton) }
        return currentFlavor == .unified ? config.unifiedVoiceButton : config.voiceButton
    }
    private var activeMatcher: AXLabelMatcher {
        if webMode { return union(config.activeIndicator, config.unifiedActiveIndicator) }
        return currentFlavor == .unified ? config.unifiedActiveIndicator : config.activeIndicator
    }
    private var endMatcher: AXLabelMatcher {
        if webMode { return union(config.endButton, config.unifiedEndButton) }
        return currentFlavor == .unified ? config.unifiedEndButton : config.endButton
    }
    private var newChatMatcher: AXLabelMatcher { currentFlavor == .unified ? config.unifiedNewChatMenu : config.newChatMenu }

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

    private func notFoundOutcome() -> VoiceStartOutcome {
        let which: String
        switch config.appSelection {
        case .auto: which = "ChatGPT baru (com.openai.codex) maupun ChatGPT Classic (com.openai.chat)"
        case .unified: which = "ChatGPT baru (com.openai.codex)"
        case .classic: which = "ChatGPT Classic (com.openai.chat)"
        case .custom: which = "aplikasi dengan bundle id \(config.bundleID)"
        }
        return .failed(reason: "Laras tidak menemukan \(which) di Mac ini.",
                       steps: ["Pasang aplikasi ChatGPT dari chatgpt.com/download, pindahkan ke folder Applications, buka sekali dan login.",
                               "Kalau ChatGPT sudah terpasang, tekan Periksa ulang di halaman ChatGPT Voice dan lihat daftar lokasi yang diperiksa.",
                               "Atau pilih ChatGPT Web di halaman ChatGPT Voice."])
    }

    private func isFrontmost(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    /// Membawa ChatGPT ke depan. Sejak macOS 14 aplikasi latar (seperti Hey Laras saat
    /// aplikasi lain sedang dipakai) tidak selalu boleh mengaktifkan aplikasi lain lewat
    /// `activate`, jadi Laras juga memakai Aksesibilitas (AXFrontmost dan AXRaise jendela)
    /// dan membuka ulang aplikasinya, lalu menunggu sampai ChatGPT benar-benar di depan.
    @discardableResult
    private func bringToFront(_ app: NSRunningApplication, url: URL, ax: AXNode, timeout: Double = 4) async -> Bool {
        let pid = app.processIdentifier
        let deadline = Date().addingTimeInterval(timeout)
        var attempt = 0
        while Date() < deadline {
            if isFrontmost(pid) { return true }
            if app.isHidden { app.unhide() }
            switch attempt % 3 {
            case 0:
                app.activate(options: [.activateAllWindows])
            case 1:
                ax.setBool(kAXFrontmostAttribute as String, true)
                if let w = ax.windows.first {
                    if let minimized = w.bool(kAXMinimizedAttribute as String), minimized { w.setBool(kAXMinimizedAttribute as String, false) }
                    _ = w.perform(kAXRaiseAction as String)
                    w.setBool(kAXMainAttribute as String, true)
                }
            default:
                let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            }
            attempt += 1
            for _ in 0..<5 {
                await sleep(0.1)
                if isFrontmost(pid) { break }
            }
        }
        let ok = isFrontmost(pid)
        if !ok {
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
            LarasLog.shared.warn("chatgpt", "ChatGPT tidak bisa dibawa ke depan dalam \(Int(timeout)) dtk (yang di depan: \(front))")
        }
        return ok
    }

    private func startDesktop() async -> VoiceStartOutcome {
        currentTarget = .desktop
        webMode = false
        guard let found = resolvedApp() else { return notFoundOutcome() }
        let unified = found.flavor == .unified || (found.flavor == .custom && config.customBehavesLikeUnified)
        currentFlavor = unified ? .unified : .classic
        let appURL = found.url
        let existing = NSRunningApplication.runningApplications(withBundleIdentifier: found.bundleID).first
        let wasRunning = existing != nil
        let app: NSRunningApplication
        if let r = existing {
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
        if unified {
            // ChatGPT baru berbasis Electron: pohon aksesibilitasnya baru terbuka bila diminta.
            ax.setBool("AXManualAccessibility", true)
            ax.setBool("AXEnhancedUserInterface", true)
        }
        LarasLog.shared.info("chatgpt", "Memakai \(found.flavor.label) \(found.version) di \(appURL.path)")

        // Tunggu jendela siap.
        let deadline = Date().addingTimeInterval(config.launchTimeout)
        var hasWindow = false
        while Date() < deadline {
            if !ax.windows.isEmpty { hasWindow = true; break }
            if wasRunning {
                // Aplikasi berjalan tanpa jendela: minta jendela utama.
                app.activate(options: [.activateAllWindows])
                if !unified { _ = KeyShortcut.parse("cmd+0")?.post(toPid: app.processIdentifier) }
                else { NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil) }
            }
            await sleep(0.4)
        }
        guard hasWindow else {
            return .failed(reason: "Jendela ChatGPT tidak muncul dalam \(Int(config.launchTimeout)) detik.",
                           steps: ["Pastikan ChatGPT sudah login dan tidak menampilkan layar pembaruan.", "Buka jendela ChatGPT sekali secara manual."])
        }
        let front = await bringToFront(app, url: appURL, ax: ax)
        if unified {
            ax.setBool("AXManualAccessibility", true)
            await sleep(front ? 0.8 : 0.4)
        } else {
            await sleep(0.3)
        }

        if voiceActive(in: ax) {
            lastMethod = "desktop"
            return .alreadyActive
        }

        var newChatDone = false
        if !unified, config.useDeepLink, config.start == .newChat,
           let link = URL(string: config.deepLinkNewVoice), link.scheme == "chatgpt" {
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
            if !pressMenu(in: ax, matcher: newChatMatcher) {
                _ = KeyShortcut.parse(config.newChatShortcut)?.post(toPid: app.processIdentifier)
            }
            await sleep(0.8)
        }

        if !unified {
            return await pressVoice(ax: ax, pid: app.processIdentifier, methodName: "ChatGPT Desktop (Aksesibilitas)")
        }

        // ChatGPT baru: tombol Voice lewat Aksesibilitas dulu (bisa ditekan walau ChatGPT
        // tidak di depan), lalu pintasan bawaan "Start voice mode" hanya bila ChatGPT di depan.
        let r = await pressVoice(ax: ax, pid: app.processIdentifier, methodName: "ChatGPT (tombol Voice)")
        if case .failed = r {} else { return r }
        guard let sc = KeyShortcut.parse(config.unifiedVoiceShortcut) else {
            return .failed(reason: "Tombol Voice tidak ditemukan dan pintasan Voice '\(config.unifiedVoiceShortcut)' tidak valid.",
                           steps: ["Isi pintasan Voice ChatGPT di halaman ChatGPT Voice (bawaan ChatGPT: Control + Shift + V)."])
        }
        onConnecting?()
        guard await bringToFront(app, url: appURL, ax: ax, timeout: 3) else {
            // Pintasan yang dikirim saat aplikasi lain di depan akan masuk ke aplikasi itu.
            return .failed(reason: "Tombol Voice tidak ditemukan, dan ChatGPT tidak bisa dibawa ke depan untuk memakai pintasan Voice.",
                           steps: ["Klik jendela ChatGPT sekali, lalu panggil Hey Laras lagi.",
                                   "Bila memakai Stage Manager, pastikan jendela ChatGPT tidak diperkecil (minimize)."])
        }
        await sleep(0.3)
        LarasLog.shared.info("chatgpt", "Mengirim pintasan Voice \(config.unifiedVoiceShortcut) ke ChatGPT (ChatGPT di depan)")
        guard sc.post() else {
            return .failed(reason: "Pintasan Voice tidak bisa dikirim.", steps: ["Cek izin Aksesibilitas Hey Laras."])
        }
        let method = "ChatGPT (pintasan \(config.unifiedVoiceShortcut))"
        lastMethod = method
        let vDeadline = Date().addingTimeInterval(config.verifyTimeout)
        while Date() < vDeadline {
            await sleep(0.5)
            if voiceActive(in: ax) { return .verified(method: method) }
        }
        // Pintasan tidak terbukti: tombol Voice mungkin baru muncul sekarang.
        let saved = config.findTimeout
        config.findTimeout = 3
        let retry = await pressVoice(ax: ax, pid: app.processIdentifier, methodName: "ChatGPT (tombol Voice)")
        config.findTimeout = saved
        if case .failed = retry { return .pressedUnverified(method: method) }
        return retry
    }

    private func pressVoice(ax: AXNode, pid: pid_t, methodName: String) async -> VoiceStartOutcome {
        onConnecting?()
        let deadline = Date().addingTimeInterval(config.findTimeout)
        var chosen: AXCandidate?
        var round = 0
        while Date() < deadline {
            if currentFlavor == .unified, round % 3 == 0 { ax.setBool("AXManualAccessibility", true) }
            round += 1
            let roots = ax.windows.isEmpty ? [ax] : ax.windows
            var all: [AXCandidate] = []
            for w in roots { all += AXFinder.candidates(in: w, matcher: voiceMatcher, maxNodes: currentFlavor == .unified || webMode ? 12000 : 6000) }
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
        webMode = true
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
        for w in roots where !AXFinder.candidates(in: w, matcher: activeMatcher, maxNodes: currentFlavor == .unified || webMode ? 12000 : 4000).isEmpty { return true }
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
            if let c = AXFinder.candidates(in: w, matcher: endMatcher).first(where: { $0.node.actions.contains(kAXPressAction) }) {
                return c.node.perform(kAXPressAction) == .success
            }
        }
        // Cadangan: deep link akhiri Voice (hanya ChatGPT Desktop).
        if currentTarget == .desktop, currentFlavor == .classic, config.useDeepLink, let link = URL(string: config.deepLinkEndVoice), link.scheme == "chatgpt",
           let appURL = resolvedApp()?.url {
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
        if app.bundleIdentifier != ChatGPTConfig.classicBundleID {
            ax.setBool("AXManualAccessibility", true); ax.setBool("AXEnhancedUserInterface", true); currentFlavor = .unified
        } else { currentFlavor = .classic }
        var out = "ChatGPT pid \(app.processIdentifier) (\(app.bundleIdentifier ?? "?"))\n"
        if let bar = ax.menuBar { out += "== Menu ==\n" + AXFinder.dump(bar, maxNodes: 1200) + "\n" }
        for (i, w) in ax.windows.enumerated() {
            out += "== Jendela \(i + 1): \(w.title) ==\n" + AXFinder.dump(w) + "\n"
        }
        var roles: [String: Int] = [:]
        for w in ax.windows { w.walk(maxNodes: 12000) { n, _ in roles[n.role, default: 0] += 1; return true } }
        out += "== Jumlah elemen per peran ==\n" + roles.sorted { $0.value > $1.value }.prefix(15).map { "\($0.key): \($0.value)" }.joined(separator: ", ") + "\n"
        let voice = ax.windows.flatMap { AXFinder.candidates(in: $0, matcher: voiceMatcher, maxNodes: 12000) }
        out += "\n== Kandidat tombol Voice ==\n" + (voice.isEmpty ? "(tidak ada)" : voice.prefix(5).map { "\($0.score) \($0.role): \($0.label)" }.joined(separator: "\n"))
        let active = ax.windows.flatMap { AXFinder.candidates(in: $0, matcher: activeMatcher) }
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
        guard let appURL = resolvedApp()?.url else {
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
