import Foundation

/// Integrasi OpenClaw yang sudah terpasang di Mac.
/// Protokol yang dipakai (terverifikasi dari dokumentasi resmi docs.openclaw.ai/gateway/openai-http-api):
/// - Gateway lokal, port bawaan 18789.
/// - POST /v1/chat/completions (harus diaktifkan: gateway.http.endpoints.chatCompletions.enabled = true)
/// - GET /v1/models (daftar agent), Authorization: Bearer <token/password gateway>
/// - model "openclaw/default" atau "openclaw/<agentId>", sesi berlanjut lewat kolom `user` yang sama.
public struct OpenClawStatus: Sendable {
    public var cliPath: String?
    public var version: String?
    public var configPath: String?
    public var configPort: Int?
    public var chatEndpointEnabledInConfig: Bool?
    public var authModeInConfig: String?
    public var gatewayReachable: Bool = false
    public var gatewayMessage: String = ""
    public var agents: [String] = []
}

public enum OpenClawDetector {
    static var searchPaths: [String] {
        let home = NSHomeDirectory()
        var p = ["/opt/homebrew/bin/openclaw", "/usr/local/bin/openclaw", "\(home)/.local/bin/openclaw", "\(home)/.npm-global/bin/openclaw",
                 "\(home)/.bun/bin/openclaw", "\(home)/.volta/bin/openclaw", "\(home)/Library/pnpm/openclaw"]
        if let nvm = try? FileManager.default.contentsOfDirectory(atPath: "\(home)/.nvm/versions/node") {
            p += nvm.map { "\(home)/.nvm/versions/node/\($0)/bin/openclaw" }
        }
        return p
    }

    public static func findCLI() -> String? {
        searchPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static var configPath: String {
        if let env = ProcessInfo.processInfo.environment["OPENCLAW_CONFIG_PATH"], !env.isEmpty { return env }
        return NSHomeDirectory() + "/.openclaw/openclaw.json"
    }

    /// Membaca petunjuk dari berkas konfigurasi (JSON5) tanpa mengambil token/password.
    public static func readConfigHints(_ text: String) -> (port: Int?, chatEnabled: Bool?, authMode: String?) {
        func firstMatch(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
            let r = NSRange(text.startIndex..., in: text)
            guard let m = re.firstMatch(in: text, range: r), m.numberOfRanges > 1, let rr = Range(m.range(at: 1), in: text) else { return nil }
            return String(text[rr])
        }
        let port = firstMatch("gateway\\s*\"?\\s*:\\s*\\{[^}]*?\"?port\"?\\s*:\\s*(\\d{2,5})").flatMap { Int($0) }
            ?? firstMatch("\"?port\"?\\s*:\\s*(\\d{4,5})").flatMap { Int($0) }
        let chat = firstMatch("chatCompletions\"?\\s*:\\s*\\{[^}]*?\"?enabled\"?\\s*:\\s*(true|false)").map { $0 == "true" }
        let mode = firstMatch("auth\"?\\s*:\\s*\\{[^}]*?\"?mode\"?\\s*:\\s*[\"']([a-z-]+)[\"']")
        return (port, chat, mode)
    }

    public static func detect() async -> OpenClawStatus {
        var st = OpenClawStatus()
        st.cliPath = findCLI()
        if let cli = st.cliPath {
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
            let r = await MacAutomation.runProcess(cli, ["--version"], timeout: 15, environment: env)
            let v = (r.stdout + r.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            st.version = v.isEmpty ? nil : String(v.split(separator: "\n").first ?? "")
        }
        let cfg = configPath
        if FileManager.default.fileExists(atPath: cfg), let text = try? String(contentsOfFile: cfg, encoding: .utf8) {
            st.configPath = cfg
            let h = readConfigHints(text)
            st.configPort = h.port
            st.chatEndpointEnabledInConfig = h.chatEnabled
            st.authModeInConfig = h.authMode
        }
        return st
    }
}

/// Klien gateway OpenClaw untuk mode OpenClaw (terpisah dari ChatGPT Voice).
public final class OpenClawClient: @unchecked Sendable {
    public let ai: AIClient
    public init(ai: AIClient) { self.ai = ai }

    public func checkGateway(_ cfg: ProviderConfig) async -> (ok: Bool, message: String, agents: [String]) {
        do {
            let models = try await ai.listModels(.openclaw, cfg)
            return (true, "Gateway OpenClaw menjawab. Agent: \(models.isEmpty ? "-" : models.joined(separator: ", "))", models)
        } catch let e as ProviderError {
            switch e {
            case .http(404, _):
                return (false, "Gateway berjalan, tetapi endpoint OpenAI-compatible belum aktif. Tambahkan gateway.http.endpoints.chatCompletions.enabled: true di ~/.openclaw/openclaw.json lalu restart gateway.", [])
            case .http(401, _), .http(403, _):
                return (false, "Gateway menolak token. Isi token atau password gateway OpenClaw di halaman ini.", [])
            case .network:
                return (false, "Gateway OpenClaw tidak bisa dihubungi di \(cfg.baseURL). Pastikan gateway berjalan (mis. `openclaw gateway`).", [])
            default:
                return (false, e.localizedDescription, [])
            }
        } catch {
            return (false, error.localizedDescription, [])
        }
    }

    /// Mengirim instruksi ke agent OpenClaw. Sesi yang sama dipakai untuk memeriksa progres.
    public func send(_ text: String, cfg: ProviderConfig, session: String, skillInstructions: [String] = []) async throws -> ChatResult {
        var msgs: [ChatMessage] = []
        if !skillInstructions.isEmpty {
            msgs.append(ChatMessage(role: "system", content: "Instruksi tambahan dari pengguna (skill Hey Laras):\n" + skillInstructions.joined(separator: "\n")))
        }
        msgs.append(ChatMessage(role: "user", content: text))
        return try await ai.chat(.openclaw, cfg, messages: msgs, sessionUser: "heylaras:\(session)")
    }
}
