import Foundation

public struct ChatMessage: Codable, Equatable, Sendable {
    public var role: String   // system | user | assistant
    public var content: String
    public init(role: String, content: String) { self.role = role; self.content = content }
}

public struct TokenUsage: Equatable, Sendable {
    public var input: Int
    public var output: Int
    public init(input: Int, output: Int) { self.input = input; self.output = output }
}

public struct ChatResult: Sendable {
    public let text: String
    public let usage: TokenUsage?
    public let model: String
}

/// Pengaturan satu penyedia AI. API key ada di Keychain (akun = kind.rawValue).
public struct ProviderConfig: Codable, Equatable, Sendable {
    public var baseURL: String
    public var model: String
    public var temperature: Double = 0.7
    public var maxTokens: Int = 800
    public var timeout: Double = 60
    /// Harga per 1 juta token (USD), diisi pengguna dari halaman harga resmi. 0 = belum diisi.
    public var priceInputPerMillion: Double = 0
    public var priceOutputPerMillion: Double = 0
    /// Persetujuan eksplisit untuk memakai API berbayar.
    public var allowPaidUse: Bool = false
    /// Khusus OpenClaw: id agent (kosong = default).
    public var agentID: String = ""

    public init(baseURL: String, model: String) { self.baseURL = baseURL; self.model = model }
}

public struct ProviderSettings: Codable, Equatable, Sendable {
    public var gemini = ProviderConfig(baseURL: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-3.8-flash")
    public var deepseek = ProviderConfig(baseURL: "https://api.deepseek.com", model: "deepseek-flash")
    public var openai = ProviderConfig(baseURL: "https://api.openai.com/v1", model: "")
    public var ollama = ProviderConfig(baseURL: "http://localhost:11434/v1", model: "")
    public var openclaw = ProviderConfig(baseURL: "http://127.0.0.1:18789/v1", model: "openclaw/default")
    public var systemPrompt: String = "Kamu adalah Laras, asisten suara pribadi berbahasa Indonesia yang ramah dan ringkas. Jawab singkat dan jelas karena jawabanmu akan dibacakan. Hindari format Markdown, tabel, dan daftar panjang."
    public init() {}

    public subscript(kind: ProviderKind) -> ProviderConfig? {
        get {
            switch kind {
            case .gemini: return gemini
            case .deepseek: return deepseek
            case .openai: return openai
            case .ollama: return ollama
            case .openclaw: return openclaw
            case .chatgpt: return nil
            }
        }
        set {
            guard let v = newValue else { return }
            switch kind {
            case .gemini: gemini = v
            case .deepseek: deepseek = v
            case .openai: openai = v
            case .ollama: ollama = v
            case .openclaw: openclaw = v
            case .chatgpt: break
            }
        }
    }
}

public enum ProviderError: Error, LocalizedError, Equatable {
    case notConfigured(String)
    case noConsent(String)
    case http(Int, String)
    case invalidResponse(String)
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let s): return s
        case .noConsent(let s): return s
        case .http(let code, let body):
            switch code {
            case 401, 403: return "API key ditolak (HTTP \(code)). Periksa kunci di halaman AI Provider."
            case 404: return "Alamat atau model tidak ditemukan (HTTP 404). \(body.prefix(160))"
            case 429: return "Batas pemakaian atau kuota tercapai (HTTP 429)."
            default: return "Server menjawab HTTP \(code): \(body.prefix(200))"
            }
        case .invalidResponse(let s): return "Jawaban tidak terbaca: \(s)"
        case .network(let s): return "Koneksi gagal: \(s)"
        }
    }
}

public enum CostEstimator {
    public static func cost(_ u: TokenUsage, config: ProviderConfig) -> Double {
        Double(u.input) / 1_000_000 * config.priceInputPerMillion + Double(u.output) / 1_000_000 * config.priceOutputPerMillion
    }
}

/// Klien HTTP untuk penyedia AI. Satu kelas untuk API gaya OpenAI (OpenAI, DeepSeek,
/// Ollama, gateway OpenClaw) dan satu jalur khusus untuk Gemini.
public final class AIClient: @unchecked Sendable {
    public let session: URLSession
    public var apiKeyProvider: (ProviderKind) -> String?

    public init(session: URLSession = .shared, apiKeyProvider: @escaping (ProviderKind) -> String? = { Keychain.get($0.rawValue) }) {
        self.session = session
        self.apiKeyProvider = apiKeyProvider
    }

    public func requiresKey(_ kind: ProviderKind) -> Bool {
        kind == .gemini || kind == .deepseek || kind == .openai
    }

    func trimmedBase(_ s: String) -> String {
        var b = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return b
    }

    func check(_ kind: ProviderKind, _ cfg: ProviderConfig) throws -> String? {
        let key = apiKeyProvider(kind)
        if requiresKey(kind) {
            guard let k = key, !k.isEmpty else { throw ProviderError.notConfigured("API key \(kind.label) belum diisi.") }
            guard cfg.allowPaidUse else { throw ProviderError.noConsent("Pemakaian \(kind.label) (API berbayar) belum Anda izinkan di halaman AI Provider.") }
        }
        guard !cfg.model.isEmpty else { throw ProviderError.notConfigured("Model \(kind.label) belum dipilih.") }
        return key
    }

    /// Daftar model. Tidak memakai token (gratis), dipakai juga sebagai uji koneksi.
    public func listModels(_ kind: ProviderKind, _ cfg: ProviderConfig) async throws -> [String] {
        let key = apiKeyProvider(kind)
        if requiresKey(kind), (key ?? "").isEmpty { throw ProviderError.notConfigured("API key \(kind.label) belum diisi.") }
        let base = trimmedBase(cfg.baseURL)
        if kind == .gemini {
            var req = URLRequest(url: URL(string: base + "/models?pageSize=200")!)
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            req.timeoutInterval = min(cfg.timeout, 20)
            let json = try await send(req)
            let models = (json["models"] as? [[String: Any]]) ?? []
            return models.filter { (($0["supportedGenerationMethods"] as? [String]) ?? []).contains("generateContent") }
                .compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }
                .sorted()
        }
        guard let url = URL(string: base + "/models") else { throw ProviderError.notConfigured("Base URL tidak valid") }
        var req = URLRequest(url: url)
        if let k = key, !k.isEmpty { req.setValue("Bearer \(k)", forHTTPHeaderField: "Authorization") }
        req.timeoutInterval = min(cfg.timeout, 20)
        let json = try await send(req)
        let data = (json["data"] as? [[String: Any]]) ?? []
        return data.compactMap { $0["id"] as? String }.sorted()
    }

    /// Mengirim percakapan. `sessionUser` dipakai OpenClaw agar sesi berlanjut.
    public func chat(_ kind: ProviderKind, _ cfg: ProviderConfig, messages: [ChatMessage], sessionUser: String? = nil) async throws -> ChatResult {
        let key = try check(kind, cfg)
        let base = trimmedBase(cfg.baseURL)
        if kind == .gemini { return try await gemini(base: base, key: key ?? "", cfg: cfg, messages: messages) }

        guard let url = URL(string: base + "/chat/completions") else { throw ProviderError.notConfigured("Base URL tidak valid") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = cfg.timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let k = key, !k.isEmpty { req.setValue("Bearer \(k)", forHTTPHeaderField: "Authorization") }
        var body: [String: Any] = [
            "model": cfg.model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "stream": false
        ]
        if kind == .openclaw {
            if !cfg.agentID.isEmpty { req.setValue(cfg.agentID, forHTTPHeaderField: "x-openclaw-agent-id") }
            if let u = sessionUser { body["user"] = u }
        } else {
            body["temperature"] = cfg.temperature
            body[kind == .openai ? "max_completion_tokens" : "max_tokens"] = cfg.maxTokens
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await send(req)
        guard let choices = json["choices"] as? [[String: Any]], let msg = choices.first?["message"] as? [String: Any] else {
            throw ProviderError.invalidResponse("tidak ada 'choices'")
        }
        let text = (msg["content"] as? String) ?? ""
        var usage: TokenUsage?
        if let u = json["usage"] as? [String: Any] {
            usage = TokenUsage(input: (u["prompt_tokens"] as? Int) ?? 0, output: (u["completion_tokens"] as? Int) ?? 0)
        }
        return ChatResult(text: text.trimmingCharacters(in: .whitespacesAndNewlines), usage: usage, model: (json["model"] as? String) ?? cfg.model)
    }

    private func gemini(base: String, key: String, cfg: ProviderConfig, messages: [ChatMessage]) async throws -> ChatResult {
        let model = cfg.model.hasPrefix("models/") ? String(cfg.model.dropFirst(7)) : cfg.model
        guard let url = URL(string: "\(base)/models/\(model):generateContent") else { throw ProviderError.notConfigured("Model tidak valid") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = cfg.timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let system = messages.filter { $0.role == "system" }.map { $0.content }.joined(separator: "\n\n")
        let contents: [[String: Any]] = messages.filter { $0.role != "system" }.map {
            ["role": $0.role == "assistant" ? "model" : "user", "parts": [["text": $0.content]]]
        }
        var body: [String: Any] = [
            "contents": contents,
            "generationConfig": ["temperature": cfg.temperature, "maxOutputTokens": cfg.maxTokens]
        ]
        if !system.isEmpty { body["systemInstruction"] = ["parts": [["text": system]]] }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await send(req)
        let cands = (json["candidates"] as? [[String: Any]]) ?? []
        let parts = ((cands.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
        let text = parts.compactMap { $0["text"] as? String }.joined()
        if text.isEmpty, let fb = json["promptFeedback"] as? [String: Any] {
            throw ProviderError.invalidResponse("diblokir: \(fb["blockReason"] ?? "?")")
        }
        var usage: TokenUsage?
        if let u = json["usageMetadata"] as? [String: Any] {
            usage = TokenUsage(input: (u["promptTokenCount"] as? Int) ?? 0, output: ((u["candidatesTokenCount"] as? Int) ?? 0) + ((u["thoughtsTokenCount"] as? Int) ?? 0))
        }
        return ChatResult(text: text.trimmingCharacters(in: .whitespacesAndNewlines), usage: usage, model: model)
    }

    private func send(_ req: URLRequest) async throws -> [String: Any] {
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw ProviderError.network(error.localizedDescription)
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw ProviderError.http(code, LarasLog.redact(String(data: data, encoding: .utf8) ?? ""))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError.invalidResponse(String(data: data.prefix(200), encoding: .utf8) ?? "")
        }
        return obj
    }
}

/// Membersihkan teks jawaban AI agar enak dibacakan (tanpa Markdown).
public enum SpeakableText {
    public static func clean(_ s: String) -> String {
        var t = s
        for (p, r) in [("\\*\\*", ""), ("__", ""), ("`{1,3}", ""), ("^#{1,6}\\s*", ""), ("^\\s*[-*•]\\s+", ""), ("\\[(.*?)\\]\\((.*?)\\)", "$1")] {
            if let re = try? NSRegularExpression(pattern: p, options: [.anchorsMatchLines]) {
                t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: r)
            }
        }
        return t.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
