import Foundation

/// Log aplikasi di memori (tidak ditulis ke disk). Pesan disaring agar
/// tidak memuat API key atau token.
public final class LarasLog: @unchecked Sendable {
    public static let shared = LarasLog()

    public struct Entry: Identifiable, Sendable {
        public let id = UUID()
        public let date: Date
        public let level: String
        public let category: String
        public let message: String
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private let limit = 500
    public var onChange: (() -> Void)?

    public func info(_ category: String, _ message: String) { add("INFO", category, message) }
    public func warn(_ category: String, _ message: String) { add("WARN", category, message) }
    public func error(_ category: String, _ message: String) { add("ERROR", category, message) }

    public func add(_ level: String, _ category: String, _ message: String) {
        let clean = LarasLog.redact(message)
        lock.lock()
        entries.append(Entry(date: Date(), level: level, category: category, message: clean))
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
        lock.unlock()
        #if DEBUG
        print("[\(level)] \(category): \(clean)")
        #endif
        onChange?()
    }

    public func all() -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }

    public func clear() {
        lock.lock(); entries.removeAll(); lock.unlock()
        onChange?()
    }

    public func exportText() -> String {
        let f = ISO8601DateFormatter()
        return all().map { "\(f.string(from: $0.date)) [\($0.level)] \($0.category): \($0.message)" }.joined(separator: "\n")
    }

    /// Menyamarkan pola yang mirip kunci rahasia (sk-..., AIza..., Bearer ...).
    public static func redact(_ text: String) -> String {
        var out = text
        let patterns = [
            "sk-[A-Za-z0-9_\\-]{8,}",
            "AIza[0-9A-Za-z_\\-]{20,}",
            "(?i)bearer\\s+[A-Za-z0-9._\\-]{8,}",
            "(?i)(api[_-]?key|token|password)\\s*[:=]\\s*\\S+"
        ]
        for p in patterns {
            if let re = try? NSRegularExpression(pattern: p) {
                out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "[disamarkan]")
            }
        }
        return out
    }
}
