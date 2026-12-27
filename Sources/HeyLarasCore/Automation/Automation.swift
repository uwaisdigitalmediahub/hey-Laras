import Foundation
import AppKit
import EventKit
import IOKit.ps

/// Kategori tindakan untuk sistem izin.
public enum ActionCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case openApp, quitApp, website, fileSearch, notes, volume, systemInfo, reminders, shortcuts, workflows, shell, appleScript, openClaw
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .openApp: return "Membuka aplikasi"
        case .quitApp: return "Menutup aplikasi"
        case .website: return "Membuka website"
        case .fileSearch: return "Mencari file"
        case .notes: return "Membuat catatan (Notes)"
        case .volume: return "Mengatur volume"
        case .systemInfo: return "Membaca informasi sistem"
        case .reminders: return "Membuat pengingat"
        case .shortcuts: return "Menjalankan Apple Shortcuts"
        case .workflows: return "Menjalankan workflow"
        case .shell: return "Perintah terminal"
        case .appleScript: return "AppleScript"
        case .openClaw: return "Tugas ke OpenClaw"
        }
    }
}

public enum PermissionLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case allow, ask, deny
    public var id: String { rawValue }
    public var label: String { self == .allow ? "Izinkan" : (self == .ask ? "Tanya dulu" : "Tolak") }
}

public struct AutomationPermissions: Codable, Equatable, Sendable {
    public var levels: [String: PermissionLevel] = [
        ActionCategory.openApp.rawValue: .allow,
        ActionCategory.quitApp.rawValue: .ask,
        ActionCategory.website.rawValue: .allow,
        ActionCategory.fileSearch.rawValue: .allow,
        ActionCategory.notes.rawValue: .allow,
        ActionCategory.volume.rawValue: .allow,
        ActionCategory.systemInfo.rawValue: .allow,
        ActionCategory.reminders.rawValue: .allow,
        ActionCategory.shortcuts.rawValue: .ask,
        ActionCategory.workflows.rawValue: .ask,
        ActionCategory.shell.rawValue: .deny,
        ActionCategory.appleScript.rawValue: .deny,
        ActionCategory.openClaw.rawValue: .allow
    ]
    /// Shortcut yang boleh dijalankan tanpa konfirmasi.
    public var trustedShortcuts: [String] = []
    public init() {}

    public func level(_ c: ActionCategory) -> PermissionLevel { levels[c.rawValue] ?? .ask }
}

/// Aturan konfirmasi: tindakan yang sulit dibatalkan atau sensitif selalu butuh konfirmasi,
/// apa pun pengaturan izinnya.
public enum ConfirmationPolicy {
    static let riskyShellPatterns = ["rm ", "rm\t", "rmdir", "sudo", "mv ", "dd ", "mkfs", "diskutil", "chmod", "chown", "kill", "shutdown", "reboot",
                                     "halt", "launchctl", "defaults write", "csrutil", "spctl", "curl", "wget", "| sh", "|sh", "| bash", "> /", ">>",
                                     "osascript", "networksetup", "pmset", "security ", "git push", "scp ", "ssh ", "mail ", "sendmail", "truncate", "srm"]
    static let sensitiveWords = ["kirim", "send", "email", "e-mail", "pesan", "message", "whatsapp", "imessage", "bayar", "payment", "transfer", "pay",
                                 "hapus", "delete", "trash", "buang", "password", "kata sandi", "rekening", "share", "bagikan", "upload", "unggah"]

    public static func isRiskyShell(_ cmd: String) -> Bool {
        let c = cmd.lowercased()
        return riskyShellPatterns.contains { c.contains($0) }
    }

    public static func mentionsSensitive(_ text: String) -> Bool {
        let t = text.lowercased()
        return sensitiveWords.contains { t.contains($0) }
    }

    /// true = wajib minta konfirmasi.
    public static func requiresConfirmation(category: ActionCategory, detail: String, permissions: AutomationPermissions) -> Bool {
        switch category {
        case .shell, .appleScript: return true                 // selalu
        case .quitApp: return true                              // bisa menghilangkan pekerjaan yang belum disimpan
        case .shortcuts:
            if permissions.trustedShortcuts.contains(where: { $0.caseInsensitiveCompare(detail) == .orderedSame }) { return mentionsSensitive(detail) }
            return true
        case .workflows: return permissions.level(.workflows) != .allow || mentionsSensitive(detail)
        case .openClaw: return mentionsSensitive(detail) || permissions.level(.openClaw) == .ask
        default: return permissions.level(category) == .ask
        }
    }
}

/// Satu langkah workflow. Sintaks satu baris per langkah:
///   buka <aplikasi> | tutup <aplikasi> | url <alamat> | shortcut <nama> | tunggu <detik>
///   ucapkan <teks> | volume <0-100> | catat <teks> | shell <perintah> | applescript <kode>
public enum AutomationStep: Equatable, Sendable {
    case openApp(String), quitApp(String), openURL(String), shortcut(String), wait(Double), speak(String), volume(Int), note(String), shell(String), appleScript(String)

    public var category: ActionCategory {
        switch self {
        case .openApp: return .openApp
        case .quitApp: return .quitApp
        case .openURL: return .website
        case .shortcut: return .shortcuts
        case .wait, .speak: return .systemInfo
        case .volume: return .volume
        case .note: return .notes
        case .shell: return .shell
        case .appleScript: return .appleScript
        }
    }

    public var description: String {
        switch self {
        case .openApp(let a): return "Buka \(a)"
        case .quitApp(let a): return "Tutup \(a)"
        case .openURL(let u): return "Buka \(u)"
        case .shortcut(let s): return "Shortcut \(s)"
        case .wait(let s): return "Tunggu \(s) dtk"
        case .speak(let t): return "Ucapkan \"\(t)\""
        case .volume(let v): return "Volume \(v)%"
        case .note(let t): return "Catat \"\(t)\""
        case .shell(let c): return "Shell: \(c)"
        case .appleScript: return "AppleScript"
        }
    }

    public static func parse(_ script: String) -> (steps: [AutomationStep], errors: [String]) {
        var steps: [AutomationStep] = []
        var errors: [String] = []
        for (i, raw) in script.components(separatedBy: .newlines).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            let cmd = parts[0].lowercased()
            let arg = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            switch cmd {
            case "buka", "open": arg.isEmpty ? errors.append("Baris \(i + 1): nama aplikasi kosong") : steps.append(.openApp(arg))
            case "tutup", "quit": arg.isEmpty ? errors.append("Baris \(i + 1): nama aplikasi kosong") : steps.append(.quitApp(arg))
            case "url", "web":
                if let u = URL(string: arg.hasPrefix("http") ? arg : "https://" + arg), ["http", "https"].contains(u.scheme ?? "") { steps.append(.openURL(u.absoluteString)) }
                else { errors.append("Baris \(i + 1): alamat tidak valid") }
            case "shortcut", "pintasan": arg.isEmpty ? errors.append("Baris \(i + 1): nama shortcut kosong") : steps.append(.shortcut(arg))
            case "tunggu", "wait":
                if let s = Double(arg.replacingOccurrences(of: ",", with: ".")), s >= 0, s <= 600 { steps.append(.wait(s)) } else { errors.append("Baris \(i + 1): detik tidak valid") }
            case "ucapkan", "say": steps.append(.speak(arg))
            case "volume":
                if let v = Int(arg), (0...100).contains(v) { steps.append(.volume(v)) } else { errors.append("Baris \(i + 1): volume 0–100") }
            case "catat", "note": steps.append(.note(arg))
            case "shell": arg.isEmpty ? errors.append("Baris \(i + 1): perintah kosong") : steps.append(.shell(arg))
            case "applescript": arg.isEmpty ? errors.append("Baris \(i + 1): kode kosong") : steps.append(.appleScript(arg))
            default: errors.append("Baris \(i + 1): langkah \"\(cmd)\" tidak dikenal")
            }
        }
        return (steps, errors)
    }
}

/// Pelaksana tindakan Mac. Semua memakai API resmi macOS, AppleScript, atau /usr/bin/shortcuts.
@MainActor
public final class MacAutomation {
    public init() {}

    public struct Outcome: Sendable {
        public let ok: Bool
        public let message: String
        public init(_ ok: Bool, _ message: String) { self.ok = ok; self.message = message }
    }

    // MARK: Aplikasi

    public func findApp(_ name: String) -> URL? {
        let target = name.lowercased().replacingOccurrences(of: ".app", with: "")
        let aliases: [String: String] = ["catatan": "notes", "kalender": "calendar", "pengingat": "reminders", "pesan": "messages", "musik": "music",
                                         "foto": "photos", "peta": "maps", "pengaturan": "system settings", "pengaturan sistem": "system settings",
                                         "kalkulator": "calculator", "terminal": "terminal", "finder": "finder", "chat gpt": "chatgpt"]
        let wanted = aliases[target] ?? target
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"]
        var best: (URL, Int)?
        for d in dirs {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: d) else { continue }
            for it in items where it.hasSuffix(".app") {
                let n = String(it.dropLast(4)).lowercased()
                let score: Int
                if n == wanted { score = 100 }
                else if n.hasPrefix(wanted) { score = 80 }
                else if n.contains(wanted) { score = 60 }
                else if WakeWordMatcher.levenshtein(n, wanted) <= 1 && wanted.count >= 4 { score = 50 }
                else { continue }
                if best == nil || score > best!.1 { best = (URL(fileURLWithPath: d).appendingPathComponent(it), score) }
            }
        }
        return best?.0
    }

    public func openApp(_ name: String) async -> Outcome {
        guard let url = findApp(name) else { return Outcome(false, "Aplikasi \(name) tidak ditemukan.") }
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            return Outcome(true, "\(url.deletingPathExtension().lastPathComponent) dibuka.")
        } catch { return Outcome(false, "Gagal membuka \(name): \(error.localizedDescription)") }
    }

    public func runningApp(_ name: String) -> NSRunningApplication? {
        let w = name.lowercased()
        return NSWorkspace.shared.runningApplications.first { ($0.localizedName ?? "").lowercased() == w }
            ?? NSWorkspace.shared.runningApplications.first { ($0.localizedName ?? "").lowercased().contains(w) && $0.activationPolicy == .regular }
    }

    public func quitApp(_ name: String) -> Outcome {
        guard let app = runningApp(name) else { return Outcome(false, "\(name) tidak sedang berjalan.") }
        if app.bundleIdentifier == Bundle.main.bundleIdentifier { return Outcome(false, "Laras tidak menutup dirinya sendiri lewat perintah ini.") }
        return app.terminate() ? Outcome(true, "\(app.localizedName ?? name) diminta menutup.") : Outcome(false, "\(name) menolak ditutup.")
    }

    public func openWebsite(_ s: String) -> Outcome {
        guard let u = URL(string: s), ["http", "https"].contains(u.scheme ?? "") else { return Outcome(false, "Alamat tidak valid.") }
        return NSWorkspace.shared.open(u) ? Outcome(true, "Membuka \(u.host ?? s).") : Outcome(false, "Gagal membuka \(s).")
    }

    // MARK: File

    public func searchFiles(_ query: String, limit: Int = 10) async -> (Outcome, [URL]) {
        let q = query.replacingOccurrences(of: "\"", with: "")
        let out = await Self.runProcess("/usr/bin/mdfind", ["-onlyin", NSHomeDirectory(), "-name", q], timeout: 15)
        let urls = out.stdout.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
            .filter { !$0.path.contains("/Library/") && !$0.lastPathComponent.hasPrefix(".") }
        let top = Array(urls.prefix(limit))
        if top.isEmpty { return (Outcome(true, "Tidak ada file dengan nama \(query)."), []) }
        let names = top.prefix(3).map { $0.lastPathComponent }.joined(separator: ", ")
        return (Outcome(true, "Ada \(urls.count) file. Teratas: \(names)."), top)
    }

    public func revealInFinder(_ urls: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(urls) }

    // MARK: Catatan

    public func createNote(_ text: String) -> Outcome {
        let body = text.isEmpty ? "Catatan dari Laras" : text
        let esc = body.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let src = "tell application \"Notes\" to make new note with properties {body:\"\(esc)\"}"
        if let err = Self.appleScript(src) {
            // Cadangan: simpan ke ~/Documents/Hey Laras Notes
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Hey Laras Notes")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let url = dir.appendingPathComponent("Catatan \(f.string(from: Date())).txt")
            if (try? body.write(to: url, atomically: true, encoding: .utf8)) != nil {
                return Outcome(true, "Notes tidak bisa dipakai (\(err)); catatan disimpan di folder Dokumen/Hey Laras Notes.")
            }
            return Outcome(false, "Catatan gagal dibuat: \(err)")
        }
        return Outcome(true, "Catatan dibuat di Notes.")
    }

    // MARK: Volume

    public func volume() -> Int? {
        let s = NSAppleScript(source: "output volume of (get volume settings)")
        var e: NSDictionary?
        let r = s?.executeAndReturnError(&e)
        return r.map { Int($0.int32Value) }
    }

    public func setVolume(_ v: Int) -> Outcome {
        let val = min(100, max(0, v))
        if let err = Self.appleScript("set volume output volume \(val) without output muted") { return Outcome(false, "Gagal mengatur volume: \(err)") }
        return Outcome(true, "Volume \(val) persen.")
    }

    public func changeVolume(_ delta: Int) -> Outcome { setVolume((volume() ?? 50) + delta) }

    public func setMuted(_ m: Bool) -> Outcome {
        if let err = Self.appleScript("set volume \(m ? "with" : "without") output muted") { return Outcome(false, err) }
        return Outcome(true, m ? "Suara dibisukan." : "Suara dinyalakan.")
    }

    // MARK: Info sistem

    public func systemInfo(_ kind: SystemInfoKind) -> Outcome {
        let id = Locale(identifier: "id_ID")
        switch kind {
        case .time:
            let f = DateFormatter(); f.locale = id; f.dateFormat = "HH.mm"
            return Outcome(true, "Sekarang pukul \(f.string(from: Date())).")
        case .date:
            let f = DateFormatter(); f.locale = id; f.dateFormat = "EEEE, d MMMM yyyy"
            return Outcome(true, "Hari ini \(f.string(from: Date())).")
        case .battery:
            return Outcome(true, Self.batteryText())
        case .memory:
            let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
            return Outcome(true, String(format: "Memori fisik %.0f GB. Hey Laras memakai %.0f MB.", total, ProcessStats.memoryMB()))
        case .disk:
            if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
               let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity {
                return Outcome(true, String(format: "Sisa penyimpanan %.0f GB dari %.0f GB.", Double(free) / 1e9, Double(total) / 1e9))
            }
            return Outcome(false, "Info penyimpanan tidak terbaca.")
        case .network:
            let ips = Self.localIPs()
            return Outcome(true, ips.isEmpty ? "Tidak ada koneksi jaringan aktif." : "Alamat IP lokal: \(ips.joined(separator: ", ")).")
        case .general:
            let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
            let up = Int(ProcessInfo.processInfo.systemUptime / 3600)
            return Outcome(true, String(format: "%@, memori %.0f GB, menyala %d jam. %@", Host.current().localizedName ?? "Mac", total, up, Self.batteryText()))
        }
    }

    static func batteryText() -> String {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return "Tidak ada baterai (memakai listrik langsung)." }
        for ps in list {
            if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
               let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 {
                return "Baterai \(cur * 100 / max) persen."
            }
        }
        return "Tidak ada baterai (memakai listrik langsung)."
    }

    static func localIPs() -> [String] {
        var out: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = p {
            let ifa = ptr.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                if name.hasPrefix("en") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                    out.append(String(cString: host))
                }
            }
            p = ifa.ifa_next
        }
        return out
    }

    // MARK: Pengingat

    private let eventStore = EKEventStore()

    public func addReminder(_ text: String, due: Date?) async -> Outcome {
        let granted: Bool
        do { granted = try await eventStore.requestFullAccessToReminders() } catch { return Outcome(false, "Izin Pengingat gagal: \(error.localizedDescription)") }
        guard granted else { return Outcome(false, "Izin Pengingat belum diberikan.") }
        let r = EKReminder(eventStore: eventStore)
        r.title = text.isEmpty ? "Pengingat dari Laras" : text
        r.calendar = eventStore.defaultCalendarForNewReminders()
        if let due {
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            r.addAlarm(EKAlarm(absoluteDate: due))
        }
        do {
            try eventStore.save(r, commit: true)
            if let due {
                let f = DateFormatter(); f.locale = Locale(identifier: "id_ID"); f.dateFormat = "EEEE HH.mm"
                return Outcome(true, "Pengingat \(r.title ?? "") dibuat untuk \(f.string(from: due)).")
            }
            return Outcome(true, "Pengingat \(r.title ?? "") dibuat.")
        } catch { return Outcome(false, "Pengingat gagal disimpan: \(error.localizedDescription)") }
    }

    // MARK: Shortcuts, shell, AppleScript

    public func runShortcut(_ name: String) async -> Outcome {
        let list = await Self.runProcess("/usr/bin/shortcuts", ["list"], timeout: 15)
        let names = list.stdout.split(separator: "\n").map(String.init)
        let match = names.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? names.first { $0.lowercased().contains(name.lowercased()) }
        guard let real = match else { return Outcome(false, "Shortcut \(name) tidak ditemukan.") }
        let r = await Self.runProcess("/usr/bin/shortcuts", ["run", real], timeout: 120)
        return r.status == 0 ? Outcome(true, "Shortcut \(real) dijalankan.") : Outcome(false, "Shortcut \(real) gagal: \(r.stderr.prefix(200))")
    }

    public func runShell(_ cmd: String) async -> Outcome {
        let r = await Self.runProcess("/bin/zsh", ["-lc", cmd], timeout: 120)
        let out = (r.stdout + r.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        return Outcome(r.status == 0, r.status == 0 ? (out.isEmpty ? "Perintah selesai." : String(out.prefix(400))) : "Perintah gagal (\(r.status)): \(out.prefix(300))")
    }

    public func runAppleScript(_ src: String) -> Outcome {
        if let e = Self.appleScript(src) { return Outcome(false, "AppleScript gagal: \(e)") }
        return Outcome(true, "AppleScript selesai.")
    }

    /// nil = berhasil, selain itu pesan error.
    static func appleScript(_ src: String) -> String? {
        guard let s = NSAppleScript(source: src) else { return "skrip tidak valid" }
        var e: NSDictionary?
        _ = s.executeAndReturnError(&e)
        if let e { return (e[NSAppleScript.errorMessage] as? String) ?? "error" }
        return nil
    }

    public struct ProcessResult: Sendable { public let status: Int32; public let stdout: String; public let stderr: String }

    public nonisolated static func runProcess(_ path: String, _ args: [String], timeout: Double, environment: [String: String]? = nil) async -> ProcessResult {
        await withCheckedContinuation { c in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                if let environment { p.environment = environment }
                let o = Pipe(), e = Pipe()
                p.standardOutput = o; p.standardError = e
                do { try p.run() } catch {
                    c.resume(returning: ProcessResult(status: -1, stdout: "", stderr: error.localizedDescription)); return
                }
                let deadline = DispatchTime.now() + timeout
                DispatchQueue.global().asyncAfter(deadline: deadline) { if p.isRunning { p.terminate() } }
                let od = o.fileHandleForReading.readDataToEndOfFile()
                let ed = e.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                c.resume(returning: ProcessResult(status: p.terminationStatus, stdout: String(data: od, encoding: .utf8) ?? "", stderr: String(data: ed, encoding: .utf8) ?? ""))
            }
        }
    }
}
