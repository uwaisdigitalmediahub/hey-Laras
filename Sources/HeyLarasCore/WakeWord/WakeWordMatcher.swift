import Foundation

/// Pilihan kata pemicu.
public enum WakePhrase: String, Codable, CaseIterable, Identifiable, Sendable {
    case heyLaras = "hey laras"
    case haloLaras = "halo laras"
    case haiLaras = "hai laras"
    case laras = "laras"
    case custom = "custom"

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .heyLaras: return "Hey Laras"
        case .haloLaras: return "Halo Laras"
        case .haiLaras: return "Hai Laras"
        case .laras: return "Laras"
        case .custom: return "Custom"
        }
    }
}

public struct WakeMatch: Equatable, Sendable {
    public let phrase: String
    /// Kata-kata setelah wake word, misalnya "buka skydive".
    public let remainder: String
    public let score: Double
}

/// Pencocok wake word dari teks hasil pengenalan ucapan lokal.
/// Teks dinormalisasi lalu dicocokkan dengan toleransi ejaan (mis. "Lara's" → "laras").
public struct WakeWordMatcher: Sendable {
    public var enabled: Set<WakePhrase>
    public var customPhrase: String
    /// Ejaan alternatif nama, mis. "larras". Ditambahkan pengguna dari hasil uji.
    public var aliases: [String]
    /// 0...1. Makin tinggi makin mudah aktif (dan makin mungkin salah aktif).
    public var sensitivity: Double

    public init(enabled: Set<WakePhrase> = [.heyLaras, .haloLaras, .haiLaras],
                customPhrase: String = "",
                aliases: [String] = [],
                sensitivity: Double = 0.5) {
        self.enabled = enabled
        self.customPhrase = customPhrase
        self.aliases = aliases
        self.sensitivity = sensitivity
    }

    static let greetingGroups: [WakePhrase: Set<String>] = [
        .heyLaras: ["hey", "hei", "hay", "he", "hi"],
        .haloLaras: ["halo", "hallo", "hello", "helo", "haloo", "alo"],
        .haiLaras: ["hai", "hi", "haii", "hy"]
    ]

    static let baseNames: Set<String> = ["laras", "larass", "larras", "larasse"]

    /// Kata yang sering keluar dari pengenal ucapan untuk "Laras" tetapi juga kata umum.
    /// Hanya diterima kalau didahului salam (hey/halo/hai).
    static let weakNames: Set<String> = ["lara", "laura", "lauras", "lares", "larus", "larasa", "larsa", "laris"]

    public static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        var out = ""
        for ch in folded {
            if ch == "'" || ch == "’" { continue } // "lara's" -> "laras"
            if ch.isLetter || ch.isNumber { out.append(ch) } else { out.append(" ") }
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    static func tokens(_ text: String) -> [String] {
        normalize(text).split(separator: " ").map(String.init)
    }

    public static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    enum NameStrength { case strong, weak }

    func nameStrength(_ token: String) -> NameStrength? {
        let aliasSet = Set(aliases.map { WakeWordMatcher.normalize($0) }.filter { !$0.isEmpty && !$0.contains(" ") })
        if WakeWordMatcher.baseNames.contains(token) || aliasSet.contains(token) { return .strong }
        if WakeWordMatcher.weakNames.contains(token) { return .weak }
        if sensitivity >= 0.7, token.count >= 5, WakeWordMatcher.levenshtein(token, "laras") <= 1 { return .weak }
        return nil
    }

    /// Mencari wake word di dalam teks. Mengembalikan nil bila tidak ada.
    public func match(_ transcript: String) -> WakeMatch? {
        var toks = WakeWordMatcher.tokens(transcript)
        guard !toks.isEmpty else { return nil }
        // "heylaras" / "hailaras" / "halolaras" (salam dan nama tersambung) -> dua kata
        var split: [String] = []
        let allGreetings = WakeWordMatcher.greetingGroups.values.reduce(Set<String>()) { $0.union($1) }
        for t in toks {
            var done = false
            for name in WakeWordMatcher.baseNames where t.count > name.count && t.hasSuffix(name) {
                let prefix = String(t.dropLast(name.count))
                if allGreetings.contains(prefix) { split.append(prefix); split.append(name); done = true; break }
            }
            if !done { split.append(t) }
        }
        toks = split
        // "lara s" -> "laras"
        var merged: [String] = []
        var i = 0
        while i < toks.count {
            if i + 1 < toks.count, toks[i] == "lara", toks[i + 1] == "s" {
                merged.append("laras"); i += 2
            } else { merged.append(toks[i]); i += 1 }
        }
        toks = merged

        var best: WakeMatch?
        func consider(_ m: WakeMatch) {
            if best == nil || m.score > best!.score { best = m }
        }

        // Custom wake word: urutan kata yang bersebelahan.
        if enabled.contains(.custom) {
            let target = WakeWordMatcher.tokens(customPhrase)
            if !target.isEmpty, toks.count >= target.count {
                for start in 0...(toks.count - target.count) {
                    var ok = true
                    var exact = true
                    for (k, t) in target.enumerated() {
                        let w = toks[start + k]
                        if w == t { continue }
                        let tol = (sensitivity >= 0.6 && t.count >= 5) ? 1 : 0
                        if tol > 0 && WakeWordMatcher.levenshtein(w, t) <= tol { exact = false; continue }
                        ok = false; break
                    }
                    if ok {
                        let rest = toks[(start + target.count)...].joined(separator: " ")
                        consider(WakeMatch(phrase: customPhrase, remainder: rest, score: exact ? 1.0 : 0.8))
                        break
                    }
                }
            }
        }

        for (idx, tok) in toks.enumerated() {
            guard let strength = nameStrength(tok) else { continue }
            let rest = idx + 1 < toks.count ? toks[(idx + 1)...].joined(separator: " ") : ""
            let exactName = WakeWordMatcher.baseNames.contains(tok)
            if idx > 0 {
                let prev = toks[idx - 1]
                for phrase in [WakePhrase.heyLaras, .haloLaras, .haiLaras] where enabled.contains(phrase) {
                    if WakeWordMatcher.greetingGroups[phrase]!.contains(prev) {
                        let score = (exactName ? 1.0 : (strength == .strong ? 0.95 : 0.82))
                        // Salam harus di awal kalimat atau dekat awal, supaya obrolan biasa tidak memicu.
                        if idx - 1 <= 2 || sensitivity >= 0.7 {
                            consider(WakeMatch(phrase: phrase.label, remainder: rest, score: score))
                        }
                    }
                }
            }
            // "Laras" saja: hanya kuat, di awal ucapan, agar obrolan yang menyebut nama tidak memicu.
            if enabled.contains(.laras), strength == .strong {
                let nearStart = idx == 0 || (idx == 1 && ["eh", "oh", "ya", "nah", "ok", "oke"].contains(toks[0]))
                if nearStart || (sensitivity >= 0.8 && toks.count <= 4) {
                    consider(WakeMatch(phrase: WakePhrase.laras.label, remainder: rest, score: exactName ? 0.9 : 0.85))
                }
            }
        }

        guard let m = best else { return nil }
        let minScore = 0.95 - 0.3 * sensitivity // sens 0.5 -> 0.8
        return m.score >= minScore ? m : nil
    }
}
