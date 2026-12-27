import Foundation

public struct MemoryItem: Identifiable, Codable, Equatable, Sendable {
    public var id: Int64
    public var category: String   // profil, preferensi, bisnis, proyek, target, instruksi, kebiasaan, lainnya
    public var content: String
    public var pinned: Bool
    public var created: Date
    public var updated: Date
    public init(id: Int64 = 0, category: String, content: String, pinned: Bool = false, created: Date = Date(), updated: Date = Date()) {
        self.id = id; self.category = category; self.content = content; self.pinned = pinned; self.created = created; self.updated = updated
    }
    public static let categories = ["Profil", "Preferensi komunikasi", "Bisnis", "Proyek aktif", "Target", "Instruksi permanen", "Kebiasaan", "Lainnya"]
}

public enum SkillPermission: String, Codable, CaseIterable, Identifiable, Sendable {
    case answerOnly, macAutomation, openClaw
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .answerOnly: return "Hanya menjawab"
        case .macAutomation: return "Boleh menjalankan otomatisasi Mac (dengan konfirmasi)"
        case .openClaw: return "Teruskan ke OpenClaw"
        }
    }
}

public struct Skill: Identifiable, Codable, Equatable, Sendable {
    public var id: Int64
    public var name: String
    public var group: String
    /// Pemicu dipisah koma, mis. "laporan bisnis, laporan omzet".
    public var triggers: String
    public var instructions: String
    public var permission: SkillPermission
    public var enabled: Bool
    public var created: Date
    public init(id: Int64 = 0, name: String, group: String = "Umum", triggers: String, instructions: String,
                permission: SkillPermission = .answerOnly, enabled: Bool = true, created: Date = Date()) {
        self.id = id; self.name = name; self.group = group; self.triggers = triggers; self.instructions = instructions
        self.permission = permission; self.enabled = enabled; self.created = created
    }

    public var triggerList: [String] {
        triggers.split(separator: ",").map { WakeWordMatcher.normalize(String($0)) }.filter { !$0.isEmpty }
    }

    public func matches(_ text: String) -> Bool {
        let t = WakeWordMatcher.normalize(text)
        return enabled && triggerList.contains { t.contains($0) }
    }
}

public struct ConversationTurn: Identifiable, Equatable, Sendable {
    public var id: Int64
    public var sessionID: String
    public var provider: String
    public var role: String
    public var text: String
    public var date: Date
}

public struct UsageRecord: Identifiable, Equatable, Sendable {
    public var id: Int64
    public var provider: String
    public var model: String
    public var inputTokens: Int
    public var outputTokens: Int
    public var cost: Double
    public var date: Date
}

public struct Workflow: Identifiable, Codable, Equatable, Sendable {
    public var id: Int64
    public var name: String
    public var triggers: String
    /// Satu langkah per baris, lihat AutomationStep.parse.
    public var script: String
    public var enabled: Bool
    public init(id: Int64 = 0, name: String, triggers: String = "", script: String, enabled: Bool = true) {
        self.id = id; self.name = name; self.triggers = triggers; self.script = script; self.enabled = enabled
    }
}

/// Penyimpanan lokal Hey Laras (SQLite) di ~/Library/Application Support/Hey Laras/laras.sqlite.
public final class LarasStore: @unchecked Sendable {
    public let db: SQLiteDB

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Hey Laras", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("laras.sqlite")
    }

    public init(path: String = LarasStore.defaultURL().path) throws {
        db = try SQLiteDB(path: path)
        try migrate()
    }

    func migrate() throws {
        try db.exec("""
        CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE IF NOT EXISTS memories (id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, content TEXT NOT NULL,
            pinned INTEGER NOT NULL DEFAULT 0, created REAL NOT NULL, updated REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS skills (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, grp TEXT NOT NULL, triggers TEXT NOT NULL,
            instructions TEXT NOT NULL, permission TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1, created REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS conversations (id INTEGER PRIMARY KEY AUTOINCREMENT, session TEXT NOT NULL, provider TEXT NOT NULL,
            role TEXT NOT NULL, text TEXT NOT NULL, created REAL NOT NULL);
        CREATE INDEX IF NOT EXISTS conv_session ON conversations(session);
        CREATE TABLE IF NOT EXISTS usage (id INTEGER PRIMARY KEY AUTOINCREMENT, provider TEXT NOT NULL, model TEXT NOT NULL,
            input INTEGER NOT NULL, output INTEGER NOT NULL, cost REAL NOT NULL, created REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS workflows (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, triggers TEXT NOT NULL,
            script TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1);
        INSERT OR IGNORE INTO meta(key, value) VALUES ('schema', '1');
        """)
    }

    // MARK: Memori

    @discardableResult
    public func addMemory(_ m: MemoryItem) throws -> Int64 {
        try db.run("INSERT INTO memories(category, content, pinned, created, updated) VALUES (?,?,?,?,?)",
                   [.text(m.category), .text(m.content), .int(m.pinned ? 1 : 0), .double(m.created.timeIntervalSince1970), .double(Date().timeIntervalSince1970)])
    }

    public func updateMemory(_ m: MemoryItem) throws {
        try db.run("UPDATE memories SET category=?, content=?, pinned=?, updated=? WHERE id=?",
                   [.text(m.category), .text(m.content), .int(m.pinned ? 1 : 0), .double(Date().timeIntervalSince1970), .int(m.id)])
    }

    public func deleteMemory(id: Int64) throws { try db.run("DELETE FROM memories WHERE id=?", [.int(id)]) }

    public func memories(search: String = "") throws -> [MemoryItem] {
        let rows: [[String: SQLValue]]
        if search.isEmpty {
            rows = try db.query("SELECT * FROM memories ORDER BY pinned DESC, updated DESC")
        } else {
            rows = try db.query("SELECT * FROM memories WHERE content LIKE ? OR category LIKE ? ORDER BY pinned DESC, updated DESC",
                                [.text("%\(search)%"), .text("%\(search)%")])
        }
        return rows.map { MemoryItem(id: $0.int("id"), category: $0.str("category"), content: $0.str("content"),
                                     pinned: $0.int("pinned") == 1, created: $0.date("created"), updated: $0.date("updated")) }
    }

    /// Memori yang relevan untuk satu pertanyaan: semua yang disematkan + yang mengandung kata kunci.
    public func relevantMemories(for text: String, limit: Int = 10) throws -> [MemoryItem] {
        let all = try memories()
        let words = Set(WakeWordMatcher.normalize(text).split(separator: " ").map(String.init).filter { $0.count >= 4 })
        let pinned = all.filter { $0.pinned }
        let matched = all.filter { m in
            !m.pinned && words.contains { WakeWordMatcher.normalize(m.content).contains($0) }
        }
        return Array((pinned + matched).prefix(limit))
    }

    // MARK: Skill

    @discardableResult
    public func addSkill(_ s: Skill) throws -> Int64 {
        try db.run("INSERT INTO skills(name, grp, triggers, instructions, permission, enabled, created) VALUES (?,?,?,?,?,?,?)",
                   [.text(s.name), .text(s.group), .text(s.triggers), .text(s.instructions), .text(s.permission.rawValue),
                    .int(s.enabled ? 1 : 0), .double(s.created.timeIntervalSince1970)])
    }

    public func updateSkill(_ s: Skill) throws {
        try db.run("UPDATE skills SET name=?, grp=?, triggers=?, instructions=?, permission=?, enabled=? WHERE id=?",
                   [.text(s.name), .text(s.group), .text(s.triggers), .text(s.instructions), .text(s.permission.rawValue), .int(s.enabled ? 1 : 0), .int(s.id)])
    }

    public func deleteSkill(id: Int64) throws { try db.run("DELETE FROM skills WHERE id=?", [.int(id)]) }

    public func skills() throws -> [Skill] {
        try db.query("SELECT * FROM skills ORDER BY grp, name").map {
            Skill(id: $0.int("id"), name: $0.str("name"), group: $0.str("grp"), triggers: $0.str("triggers"), instructions: $0.str("instructions"),
                  permission: SkillPermission(rawValue: $0.str("permission")) ?? .answerOnly, enabled: $0.int("enabled") == 1, created: $0.date("created"))
        }
    }

    // MARK: Riwayat

    public func addTurn(session: String, provider: String, role: String, text: String) {
        _ = try? db.run("INSERT INTO conversations(session, provider, role, text, created) VALUES (?,?,?,?,?)",
                        [.text(session), .text(provider), .text(role), .text(text), .double(Date().timeIntervalSince1970)])
    }

    public func turns(session: String? = nil, search: String = "", limit: Int = 500) throws -> [ConversationTurn] {
        var sql = "SELECT * FROM conversations"
        var args: [SQLValue] = []
        var conds: [String] = []
        if let s = session { conds.append("session=?"); args.append(.text(s)) }
        if !search.isEmpty { conds.append("text LIKE ?"); args.append(.text("%\(search)%")) }
        if !conds.isEmpty { sql += " WHERE " + conds.joined(separator: " AND ") }
        sql += " ORDER BY id DESC LIMIT \(limit)"
        return try db.query(sql, args).map {
            ConversationTurn(id: $0.int("id"), sessionID: $0.str("session"), provider: $0.str("provider"), role: $0.str("role"), text: $0.str("text"), date: $0.date("created"))
        }
    }

    public func deleteSession(_ session: String) throws { try db.run("DELETE FROM conversations WHERE session=?", [.text(session)]) }
    public func deleteAllConversations() throws { try db.run("DELETE FROM conversations") }

    // MARK: Pemakaian API

    public func addUsage(provider: String, model: String, usage: TokenUsage, cost: Double) {
        _ = try? db.run("INSERT INTO usage(provider, model, input, output, cost, created) VALUES (?,?,?,?,?,?)",
                        [.text(provider), .text(model), .int(Int64(usage.input)), .int(Int64(usage.output)), .double(cost), .double(Date().timeIntervalSince1970)])
    }

    public func usage(since: Date? = nil) throws -> [UsageRecord] {
        let rows: [[String: SQLValue]]
        if let since {
            rows = try db.query("SELECT * FROM usage WHERE created >= ? ORDER BY id DESC", [.double(since.timeIntervalSince1970)])
        } else {
            rows = try db.query("SELECT * FROM usage ORDER BY id DESC LIMIT 1000")
        }
        return rows.map { UsageRecord(id: $0.int("id"), provider: $0.str("provider"), model: $0.str("model"), inputTokens: Int($0.int("input")),
                                      outputTokens: Int($0.int("output")), cost: $0.dbl("cost"), date: $0.date("created")) }
    }

    public func clearUsage() throws { try db.run("DELETE FROM usage") }

    // MARK: Workflow

    @discardableResult
    public func addWorkflow(_ w: Workflow) throws -> Int64 {
        try db.run("INSERT INTO workflows(name, triggers, script, enabled) VALUES (?,?,?,?)", [.text(w.name), .text(w.triggers), .text(w.script), .int(w.enabled ? 1 : 0)])
    }
    public func updateWorkflow(_ w: Workflow) throws {
        try db.run("UPDATE workflows SET name=?, triggers=?, script=?, enabled=? WHERE id=?", [.text(w.name), .text(w.triggers), .text(w.script), .int(w.enabled ? 1 : 0), .int(w.id)])
    }
    public func deleteWorkflow(id: Int64) throws { try db.run("DELETE FROM workflows WHERE id=?", [.int(id)]) }
    public func workflows() throws -> [Workflow] {
        try db.query("SELECT * FROM workflows ORDER BY name").map {
            Workflow(id: $0.int("id"), name: $0.str("name"), triggers: $0.str("triggers"), script: $0.str("script"), enabled: $0.int("enabled") == 1)
        }
    }

    // MARK: Hapus semua

    public func wipeAll() throws {
        try db.exec("DELETE FROM memories; DELETE FROM skills; DELETE FROM conversations; DELETE FROM usage; DELETE FROM workflows; VACUUM;")
    }
}

/// Impor dan ekspor memori / skill.
public enum MemoryExchange {
    public static func exportJSON(_ items: [MemoryItem]) throws -> Data {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        return try enc.encode(items)
    }

    public static func importJSON(_ data: Data) throws -> [MemoryItem] {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try dec.decode([MemoryItem].self, from: data)
    }

    public static func exportMarkdown(_ items: [MemoryItem]) -> String {
        var out = "# Memori Laras\n\nDiekspor \(ISO8601DateFormatter().string(from: Date()))\n"
        let groups = Dictionary(grouping: items, by: { $0.category })
        for cat in groups.keys.sorted() {
            out += "\n## \(cat)\n\n"
            for m in groups[cat]! { out += "- \(m.pinned ? "📌 " : "")\(m.content.replacingOccurrences(of: "\n", with: " "))\n" }
        }
        return out
    }

    /// Markdown: "## Kategori" lalu baris "- isi".
    public static func importMarkdown(_ text: String) -> [MemoryItem] {
        var cat = "Lainnya"
        var out: [MemoryItem] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") { cat = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces); continue }
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                var c = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                var pinned = false
                if c.hasPrefix("📌") { pinned = true; c = String(c.dropFirst()).trimmingCharacters(in: .whitespaces) }
                if !c.isEmpty { out.append(MemoryItem(category: cat, content: c, pinned: pinned)) }
            }
        }
        return out
    }

    public static func exportSkills(_ s: [Skill]) throws -> Data {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        return try enc.encode(s)
    }

    public static func importSkills(_ data: Data) throws -> [Skill] {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try dec.decode([Skill].self, from: data)
    }
}
