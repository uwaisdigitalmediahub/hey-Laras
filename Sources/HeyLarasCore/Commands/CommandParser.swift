import Foundation

/// Mode / penyedia AI yang menjawab Laras.
public enum ProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case chatgpt, gemini, deepseek, openai, ollama, openclaw
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .chatgpt: return "ChatGPT Desktop Voice"
        case .gemini: return "Google Gemini"
        case .deepseek: return "DeepSeek"
        case .openai: return "OpenAI API"
        case .ollama: return "Ollama (lokal)"
        case .openclaw: return "OpenClaw (lokal)"
        }
    }
    /// Penyedia yang memakai API berbayar.
    public var isPaidAPI: Bool { self == .gemini || self == .deepseek || self == .openai }
}

public enum SystemInfoKind: String, Equatable, Sendable { case time, date, battery, memory, disk, network, general }

public enum LarasCommand: Equatable, Sendable {
    case chatGPTVoice
    case skydive
    case standby
    case switchProvider(ProviderKind)
    case openClaw(task: String?)
    case openApp(String)
    case quitApp(String)
    case openWebsite(String)
    case searchFiles(String)
    case createNote(String)
    case setVolume(Int)
    case changeVolume(Int)
    case mute
    case unmute
    case systemInfo(SystemInfoKind)
    case reminder(text: String, due: Date?)
    case runShortcut(String)
    case runWorkflow(String)
    case remember(String)
    case teachSkill(trigger: String, instructions: String)
    case askAI(String)
}

/// Pengurai perintah suara Bahasa Indonesia dan Inggris berbasis aturan (tanpa AI, tanpa biaya).
public struct CommandParser: Sendable {
    public init() {}

    static func clean(_ s: String) -> String {
        WakeWordMatcher.normalize(s)
    }

    static func strip(_ s: String, prefixes: [String]) -> String? {
        for p in prefixes {
            if s == p { return "" }
            if s.hasPrefix(p + " ") { return String(s.dropFirst(p.count + 1)).trimmingCharacters(in: .whitespaces) }
        }
        return nil
    }

    static let politeness = ["tolong", "coba", "dong", "ya", "please", "bisa", "bisakah", "kamu", "laras", "sekarang", "sih", "deh", "nih"]

    static func dropPoliteness(_ s: String) -> String {
        var toks = s.split(separator: " ").map(String.init)
        while let f = toks.first, politeness.contains(f) { toks.removeFirst() }
        while let l = toks.last, ["dong", "ya", "please", "deh", "sekarang", "nih", "sih"].contains(l) { toks.removeLast() }
        return toks.joined(separator: " ")
    }

    public func parse(_ raw: String, now: Date = Date()) -> LarasCommand {
        let original = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var s = CommandParser.dropPoliteness(CommandParser.clean(original))
        if s.isEmpty { return .chatGPTVoice }

        // Skydive
        if s.contains("skydive") || s.contains("sky dive") || s.contains("mengendalikan komputer") || s.contains("kendalikan komputer")
            || s.contains("kontrol komputer") || s.contains("control my computer") || s.contains("control the computer") {
            return .skydive
        }

        // Kembali standby
        let stopPhrases = ["kembali ke standby", "kembali standby", "standby", "berhenti", "stop", "sudah", "selesai", "cukup", "tidur", "go to sleep", "that's all", "thats all"]
        if stopPhrases.contains(s) || s.hasPrefix("kembali ke standby") { return .standby }

        // Ganti penyedia
        if let rest = CommandParser.strip(s, prefixes: ["gunakan", "pakai", "pake", "ganti ke", "beralih ke", "pindah ke", "use", "switch to"]) ?? CommandParser.strip(s, prefixes: ["kembali ke", "back to"]) {
            if let p = CommandParser.provider(in: rest) { return .switchProvider(p) }
        }

        // OpenClaw
        if s.contains("openclaw") || s.contains("open claw") {
            var task = s
            for p in ["jalankan openclaw", "buka openclaw", "aktifkan openclaw", "run openclaw", "openclaw", "open claw"] {
                if let r = task.range(of: p) { task.removeSubrange(task.startIndex..<r.upperBound); break }
            }
            task = task.trimmingCharacters(in: .whitespaces)
            for p in ["untuk ", "tolong ", "agar ", "supaya ", "to "] where task.hasPrefix(p) { task = String(task.dropFirst(p.count)) }
            return .openClaw(task: task.isEmpty ? nil : CommandParser.tail(of: original, matching: task))
        }
        if let rest = CommandParser.strip(s, prefixes: ["suruh agent", "minta agent", "delegasikan ke agent", "delegasikan"]) {
            return .openClaw(task: rest.isEmpty ? nil : rest)
        }

        // Ajari skill: "setiap kali aku meminta X, Y"
        if let skill = CommandParser.parseSkill(original) { return skill }

        // Ingat
        if let rest = CommandParser.strip(s, prefixes: ["ingat bahwa", "ingat ya", "ingatlah", "ingat", "catat bahwa", "remember that", "remember"]), !rest.isEmpty,
           !s.hasPrefix("ingatkan") {
            return .remember(CommandParser.tail(of: original, matching: rest))
        }

        // Pengingat
        if let rest = CommandParser.strip(s, prefixes: ["ingatkan aku", "ingatkan saya", "ingatkan", "buat pengingat", "pasang pengingat", "remind me to", "remind me"]) {
            let (text, due) = CommandParser.parseReminder(rest, now: now)
            return .reminder(text: text, due: due)
        }

        // Volume
        if let v = CommandParser.parseVolume(s) { return v }

        // Info sistem
        if let k = CommandParser.parseInfo(s) { return .systemInfo(k) }

        // Shortcut & workflow
        if let rest = CommandParser.strip(s, prefixes: ["jalankan shortcut", "jalankan pintasan", "run shortcut", "buka shortcut"]), !rest.isEmpty {
            return .runShortcut(CommandParser.tail(of: original, matching: rest))
        }
        if let rest = CommandParser.strip(s, prefixes: ["jalankan workflow", "jalankan otomatisasi", "jalankan alur", "run workflow"]), !rest.isEmpty {
            return .runWorkflow(rest)
        }

        // Catatan
        if let rest = CommandParser.strip(s, prefixes: ["buat catatan", "bikin catatan", "catat", "tulis catatan", "take a note", "make a note", "note"]) {
            var r = rest
            for p in ["bahwa ", "tentang ", "isinya ", "that "] where r.hasPrefix(p) { r = String(r.dropFirst(p.count)) }
            return .createNote(r.isEmpty ? "" : CommandParser.tail(of: original, matching: r))
        }

        // Cari file
        if let rest = CommandParser.strip(s, prefixes: ["cari file", "carikan file", "cari berkas", "cari dokumen", "find file", "search file", "find files"]), !rest.isEmpty {
            return .searchFiles(rest)
        }

        // Buka website
        if let rest = CommandParser.strip(s, prefixes: ["buka website", "buka situs", "buka web", "open website", "buka"]) ,
           let site = CommandParser.website(from: original, normalized: rest) {
            return .openWebsite(site)
        }

        // Buka / tutup aplikasi
        if let rest = CommandParser.strip(s, prefixes: ["buka aplikasi", "jalankan aplikasi", "buka app", "open app", "open", "buka", "jalankan", "launch"]), !rest.isEmpty {
            if CommandParser.provider(in: rest) == .chatgpt || rest == "chatgpt voice" { return .chatGPTVoice }
            return .openApp(CommandParser.tail(of: original, matching: rest))
        }
        if let rest = CommandParser.strip(s, prefixes: ["tutup aplikasi", "tutup app", "keluar dari", "close app", "quit app", "tutup", "quit", "close"]), !rest.isEmpty {
            return .quitApp(CommandParser.tail(of: original, matching: rest))
        }

        if ["chatgpt", "chat gpt", "voice", "mode suara", "ngobrol", "ayo ngobrol"].contains(s) { return .chatGPTVoice }

        s = s.trimmingCharacters(in: .whitespaces)
        return .askAI(original)
    }

    /// Mengembalikan potongan teks asli (dengan huruf besar) yang sesuai bagian akhir hasil normalisasi.
    static func tail(of original: String, matching normalizedTail: String) -> String {
        let words = original.split(whereSeparator: { $0 == " " }).map(String.init)
        let n = normalizedTail.split(separator: " ").count
        guard n > 0, n <= words.count else { return normalizedTail }
        for start in stride(from: words.count - n, through: 0, by: -1) {
            let candidate = words[start..<(start + n)].joined(separator: " ")
            if clean(candidate) == normalizedTail {
                return candidate.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?"))
            }
        }
        return normalizedTail
    }

    public static func provider(in text: String) -> ProviderKind? {
        let t = text.replacingOccurrences(of: " ", with: "")
        if t.contains("gemini") || t.contains("jemini") { return .gemini }
        if t.contains("deepseek") || t.contains("deepsik") || t.contains("dipsik") { return .deepseek }
        if t.contains("ollama") || t.contains("olama") || t.contains("lokal") { return .ollama }
        if t.contains("openclaw") { return .openclaw }
        if t.contains("openai") || t.contains("gpt api") || t.contains("apiopenai") { return .openai }
        if t.contains("chatgpt") || t.contains("chatgbt") || t.contains("cetgpt") { return .chatgpt }
        return nil
    }

    static func website(from original: String, normalized rest: String) -> String? {
        // Cari token yang mirip domain di teks asli.
        let tokens = original.lowercased().split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        for t in tokens {
            let tt = t.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            if tt.hasPrefix("http://") || tt.hasPrefix("https://") { return tt }
            if tt.contains("."), tt.split(separator: ".").count >= 2, tt.range(of: "^[a-z0-9.-]+\\.[a-z]{2,}(/.*)?$", options: .regularExpression) != nil {
                return "https://" + tt
            }
        }
        // "buka youtube titik com"
        let r = rest.replacingOccurrences(of: " titik ", with: ".").replacingOccurrences(of: " dot ", with: ".")
        if r.range(of: "^[a-z0-9-]+\\.[a-z]{2,}$", options: .regularExpression) != nil { return "https://" + r }
        let known: [String: String] = ["youtube": "https://www.youtube.com", "google": "https://www.google.com", "gmail": "https://mail.google.com",
                                       "whatsapp web": "https://web.whatsapp.com", "chatgpt web": "https://chatgpt.com", "instagram": "https://www.instagram.com",
                                       "facebook": "https://www.facebook.com", "tokopedia": "https://www.tokopedia.com", "shopee": "https://shopee.co.id"]
        let low = rest.replacingOccurrences(of: "website ", with: "").replacingOccurrences(of: "situs ", with: "")
        if let u = known[low] { return u }
        return nil
    }

    static func parseVolume(_ s: String) -> LarasCommand? {
        let hasVolume = s.contains("volume") || s.contains("suara")
        if ["bisukan", "bisukan suara", "mute", "matikan suara", "senyapkan"].contains(s) || (s.contains("bisukan") && s.contains("volume")) { return .mute }
        if ["nyalakan suara", "unmute", "bunyikan lagi"].contains(s) { return .unmute }
        guard hasVolume else { return nil }
        if s.contains("mikrofon") { return nil }
        let nums = s.split(separator: " ").compactMap { Int($0.replacingOccurrences(of: "%", with: "")) }
        if let n = nums.first, s.contains("volume") {
            if s.contains("naik") || s.contains("tambah") || s.contains("up") { return .changeVolume(min(100, n)) }
            if s.contains("turun") || s.contains("kurang") || s.contains("down") { return .changeVolume(-min(100, n)) }
            return .setVolume(min(100, max(0, n)))
        }
        if s.contains("naik") || s.contains("keras") || s.contains("tambah") || s.contains("up") || s.contains("louder") { return .changeVolume(15) }
        if s.contains("turun") || s.contains("kecil") || s.contains("pelan") || s.contains("kurang") || s.contains("down") || s.contains("quieter") { return .changeVolume(-15) }
        if s.contains("maksimal") || s.contains("max") { return .setVolume(100) }
        return nil
    }

    static func parseInfo(_ s: String) -> SystemInfoKind? {
        let asks = ["jam berapa", "pukul berapa", "what time"]
        if asks.contains(where: { s.contains($0) }) { return .time }
        if s.contains("tanggal berapa") || s.contains("hari apa") || s.contains("what day") || s.contains("what date") { return .date }
        if s.contains("baterai") || s.contains("battery") { return .battery }
        if (s.contains("memori") || s.contains("ram") || s.contains("memory")) && (s.contains("info") || s.contains("berapa") || s.contains("pakai") || s.contains("cek") || s.contains("sisa")) { return .memory }
        if (s.contains("disk") || s.contains("penyimpanan") || s.contains("storage")) && (s.contains("sisa") || s.contains("berapa") || s.contains("cek") || s.contains("info")) { return .disk }
        if s.contains("alamat ip") || s.contains("ip address") || s.contains("koneksi internet") || s.contains("cek internet") { return .network }
        if s.contains("info sistem") || s.contains("informasi sistem") || s.contains("system info") || s.contains("status mac") { return .general }
        return nil
    }

    static func parseSkill(_ original: String) -> LarasCommand? {
        let s = clean(original)
        let starts = ["setiap kali aku", "setiap kali saya", "tiap kali aku", "tiap kali saya", "kalau aku", "jika aku", "jika saya", "kalau saya", "whenever i"]
        guard let start = starts.first(where: { s.hasPrefix($0 + " ") }) else { return nil }
        // Pisahkan pemicu dan instruksi dengan koma di teks asli.
        let parts = original.split(separator: ",", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { return nil }
        var trigger = clean(parts[0])
        trigger = String(trigger.dropFirst(start.count)).trimmingCharacters(in: .whitespaces)
        for p in ["meminta ", "minta ", "bilang ", "mengatakan ", "bertanya ", "tanya ", "ask for ", "ask ", "say "] where trigger.hasPrefix(p) {
            trigger = String(trigger.dropFirst(p.count)); break
        }
        let instructions = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard !trigger.isEmpty, !instructions.isEmpty else { return nil }
        return .teachSkill(trigger: trigger, instructions: instructions)
    }

    static func parseReminder(_ rest: String, now: Date) -> (String, Date?) {
        var toks = rest.split(separator: " ").map(String.init)
        if let f = toks.first, ["untuk", "to", "bahwa"].contains(f) { toks.removeFirst() }
        let cal = Calendar.current
        var day = cal.startOfDay(for: now)
        var hour: Int?
        var minute = 0
        var relative: TimeInterval?
        var used = Set<Int>()

        for (i, t) in toks.enumerated() {
            if t == "besok" || t == "tomorrow" { day = cal.date(byAdding: .day, value: 1, to: day)!; used.insert(i) }
            if t == "lusa" { day = cal.date(byAdding: .day, value: 2, to: day)!; used.insert(i) }
            if (t == "jam" || t == "pukul" || t == "at") && i + 1 < toks.count {
                let v = toks[i + 1]
                if let h = Int(v) { hour = h; used.formUnion([i, i + 1])
                    if i + 2 < toks.count, let m = Int(toks[i + 2]), m < 60 { minute = m; used.insert(i + 2) }
                }
            }
            if (t == "dalam" || t == "in" || t == "nanti") && i + 2 < toks.count, let n = Int(toks[i + 1]) {
                let unit = toks[i + 2]
                if unit.hasPrefix("menit") || unit.hasPrefix("minute") { relative = Double(n) * 60; used.formUnion([i, i + 1, i + 2]) }
                if unit.hasPrefix("jam") || unit.hasPrefix("hour") { relative = Double(n) * 3600; used.formUnion([i, i + 1, i + 2]) }
            }
            if ["pagi", "siang", "sore", "malam"].contains(t) { used.insert(i) }
        }
        var due: Date?
        if let r = relative {
            due = now.addingTimeInterval(r)
        } else if var h = hour {
            if toks.contains("sore") || toks.contains("malam"), h < 12 { h += 12 }
            if toks.contains("siang"), h < 11 { h += 12 }
            due = cal.date(bySettingHour: min(h, 23), minute: minute, second: 0, of: day)
            if let d = due, d < now, !toks.contains("besok") { due = cal.date(byAdding: .day, value: 1, to: d) }
        } else if day != cal.startOfDay(for: now) {
            due = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day)
        }
        let text = toks.enumerated().filter { !used.contains($0.offset) }.map { $0.element }.joined(separator: " ")
        return (text.isEmpty ? rest : text, due)
    }
}
