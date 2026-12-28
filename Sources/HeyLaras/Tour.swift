import SwiftUI
import AppKit
import HeyLarasCore
import AVFoundation

/// Mode CI: membuka setiap halaman dan menyimpan tangkapan layar jendela Hey Laras sendiri.
@MainActor
enum Tour {
    static func run(outputDir: URL) {
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let model = AppModel.shared
        model.showWindow(page: .dashboard)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            var log = ""
            guard let window = model.window else { NSApp.terminate(nil); return }
            window.setContentSize(NSSize(width: 1180, height: 820))
            for (i, p) in Page.allCases.enumerated() {
                model.nav.page = p
                try? await Task.sleep(nanoseconds: 900_000_000)
                let name = String(format: "%02d-%@.png", i + 1, p.rawValue)
                let ok = capture(window: window, to: outputDir.appendingPathComponent(name))
                log += "\(name) \(ok ? "ok" : "GAGAL")\n"
            }
            NSApp.appearance = NSAppearance(named: .darkAqua)
            model.nav.page = .dashboard
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            let ok = capture(window: window, to: outputDir.appendingPathComponent("99-dashboard-dark.png"))
            log += "99-dashboard-dark.png \(ok ? "ok" : "GAGAL")\n"
            log += String(format: "RAM saat tur: %.0f MB\n", ProcessStats.memoryMB())
            try? log.write(to: outputDir.appendingPathComponent("tour.txt"), atomically: true, encoding: .utf8)
            try? model.engine.diagnosticsReport().write(to: outputDir.appendingPathComponent("diagnostics.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    static func capture(window: NSWindow, to url: URL) -> Bool {
        guard let view = window.contentView else { return false }
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return false }
        view.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }
}

/// Uji otomatis yang dijalankan di GitHub Actions.
@MainActor
enum SelfTests {
    static func writeJSON(_ obj: Any, to url: URL) {
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: url)
        }
    }

    /// Memasukkan berkas audio (pos_*.aiff harus terdeteksi, neg_*.aiff tidak) ke jalur wake word yang sama dengan mikrofon.
    static func runWake(audioDir: URL, output: URL) {
        Task { @MainActor in
            var result: [String: Any] = [:]
            if Permissions.speech == .notDetermined {
                let granted = await withTaskGroup(of: Bool?.self) { g -> Bool? in
                    g.addTask { await Permissions.requestSpeech() }
                    g.addTask { try? await Task.sleep(nanoseconds: 15_000_000_000); return nil }
                    let first = await g.next() ?? nil
                    g.cancelAll()
                    return first
                }
                result["authRequest"] = granted.map { "\($0)" } ?? "timeout"
            }
            result["speechPermission"] = Permissions.speech.rawValue
            // Konfigurasi: "<locale>:lm" (dengan model bahasa khusus) atau "<locale>:nolm".
            let configs = ProcessInfo.processInfo.environment["LARAS_TEST_CONFIGS"]?.split(separator: ",").map(String.init)
                ?? ["en-US:lm", "en-US:nolm", "en-ID:lm", "id-ID:lm"]
            result["onDeviceLocales"] = WakeWordDetector.onDeviceLocales()
            let files = ((try? FileManager.default.contentsOfDirectory(at: audioDir, includingPropertiesForKeys: nil)) ?? [])
                .filter { ["aiff", "wav", "m4a", "caf"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            var perLocale: [[String: Any]] = []
            for conf in configs {
                let parts = conf.split(separator: ":").map(String.init)
                let loc = parts[0]
                let useLM = parts.count < 2 || parts[1] == "lm"
                let st = WakeWordDetector.status(localeID: loc)
                var entry: [String: Any] = ["locale": loc, "config": conf, "onDevice": st.onDevice, "message": st.message]
                guard st.onDevice, Permissions.speech == .granted else {
                    entry["skipped"] = true
                    perLocale.append(entry); continue
                }
                let lm = useLM ? await WakeLanguageModel.prepare(localeID: loc, customPhrase: "") : nil
                entry["languageModel"] = lm != nil
                var rows: [[String: Any]] = []
                var tp = 0, fn = 0, fp = 0, tn = 0
                var latencies: [Double] = []
                for f in files {
                    let expected = f.lastPathComponent.hasPrefix("pos_")
                    let det = WakeWordDetector(config: .init(localeID: loc,
                        matcher: WakeWordMatcher(enabled: [.heyLaras, .haloLaras, .haiLaras], sensitivity: 0.5),
                        cooldownSeconds: 0, commandGraceMs: 700))
                    var wake: WakeMatch?
                    var wakeAt: Date?
                    var transcript = ""
                    det.onWake = { m in if wake == nil { wake = m; wakeAt = Date() } }
                    det.onTranscript = { t, _ in transcript = t }
                    det.languageModel = lm
                    var row: [String: Any] = ["file": f.lastPathComponent, "expected": expected]
                    do {
                        try det.prepare()
                        let duration: Double = {
                            guard let af = try? AVAudioFileInfo.duration(f) else { return 0 }
                            return af
                        }()
                        let start = Date()
                        let feedErr: String? = await withCheckedContinuation { c in
                            DispatchQueue.global().async {
                                do { try det.feed(fileURL: f, realtimeFactor: 1.0); c.resume(returning: nil) }
                                catch { c.resume(returning: error.localizedDescription) }
                            }
                        }
                        if let e = feedErr { row["error"] = e }
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        // Audio dimulai setelah 0,6 detik sunyi; latensi dihitung dari akhir ucapan.
                        if let w = wakeAt { let speechEnd = start.addingTimeInterval(0.6 + duration); latencies.append(max(0, w.timeIntervalSince(speechEnd))) }
                    } catch {
                        row["error"] = error.localizedDescription
                    }
                    det.pause()
                    row["sessions"] = det.sessionsStarted
                    if !det.lastSessionProblem.isEmpty { row["problem"] = det.lastSessionProblem }
                    let detected = wake != nil
                    row["detected"] = detected
                    row["transcript"] = transcript
                    if let w = wake { row["phrase"] = w.phrase; row["remainder"] = w.remainder; row["score"] = w.score }
                    switch (expected, detected) {
                    case (true, true): tp += 1
                    case (true, false): fn += 1
                    case (false, true): fp += 1
                    case (false, false): tn += 1
                    }
                    rows.append(row)
                }
                entry["results"] = rows
                entry["summary"] = ["truePositive": tp, "falseNegative": fn, "falsePositive": fp, "trueNegative": tn,
                                    "positives": tp + fn, "negatives": fp + tn,
                                    "medianLatencySeconds": latencies.isEmpty ? NSNull() : latencies.sorted()[latencies.count / 2] as Any]
                perLocale.append(entry)
            }
            result["locales"] = perLocale
            result["log"] = LarasLog.shared.exportText()
            writeJSON(result, to: output)
            NSApp.terminate(nil)
        }
    }

    /// Menguji otomatisasi tombol Voice terhadap aplikasi tiruan (MockChatGPT) dengan kode yang sama.
    static func runAX(bundleID: String, output: URL, deepLink: Bool, unifiedBehavior: Bool = false, selection: ChatGPTAppSelection = .custom, background: Bool = false) {
        Task { @MainActor in
            var res: [String: Any] = ["trusted": AXPermission.isTrusted, "bundleID": bundleID, "selection": selection.rawValue]
            var cfg = ChatGPTConfig()
            cfg.appSelection = selection
            cfg.bundleID = bundleID
            cfg.customBehavesLikeUnified = unifiedBehavior
            cfg.start = .newChat
            cfg.fallbackToWeb = false
            cfg.useDeepLink = deepLink
            res["deepLink"] = deepLink
            let c = ChatGPTController(config: cfg)
            let inst = c.installation()
            res["installed"] = inst.installed
            res["resolvedBundleID"] = inst.bundleID
            res["resolvedPath"] = inst.path
            res["resolvedVersion"] = inst.version
            res["found"] = inst.found
            if background {
                // Meniru pengguna yang sedang memakai aplikasi lain: TextEdit di depan, Hey Laras di latar.
                let te = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
                let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
                _ = try? await NSWorkspace.shared.openApplication(at: te, configuration: cfg)
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                res["frontBefore"] = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
                res["heyLarasActiveBefore"] = NSApp.isActive
            }
            let t0 = Date()
            let first = await c.startVoice()
            res["frontAfter"] = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
            res["firstStart"] = "\(first)"
            res["method"] = c.lastMethod
            res["firstStartSeconds"] = Date().timeIntervalSince(t0)
            res["activeAfterStart"] = c.isVoiceActive().map { "\($0)" } ?? "unknown"
            let second = await c.startVoice()
            res["secondStart"] = "\(second)"
            res["endPressed"] = c.endVoice()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            res["activeAfterEnd"] = c.isVoiceActive().map { "\($0)" } ?? "unknown"
            res["scan"] = c.scanUI()
            writeJSON(res, to: output)
            NSApp.terminate(nil)
        }
    }
}

enum AVAudioFileInfo {
    static func duration(_ url: URL) throws -> Double {
        let f = try AVAudioFile(forReading: url)
        return Double(f.length) / f.processingFormat.sampleRate
    }
}
