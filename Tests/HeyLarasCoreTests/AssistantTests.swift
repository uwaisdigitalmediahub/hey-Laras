import XCTest
@testable import HeyLarasCore

/// URLProtocol tiruan untuk menguji klien AI tanpa jaringan.
final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data))?
    static var lastRequest: URLRequest?
    static var lastBody: Data?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        MockURLProtocol.lastRequest = request
        if let stream = request.httpBodyStream {
            stream.open(); var data = Data(); var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
            stream.close(); MockURLProtocol.lastBody = data
        } else { MockURLProtocol.lastBody = request.httpBody }
        let (code, data) = MockURLProtocol.handler?(request) ?? (500, Data())
        let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class AIClientTests: XCTestCase {
    var client: AIClient!

    override func setUp() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        client = AIClient(session: URLSession(configuration: cfg), apiKeyProvider: { _ in "test-key-123" })
    }

    func testOpenAICompatibleChat() async throws {
        MockURLProtocol.handler = { _ in
            (200, #"{"model":"deepseek-flash","choices":[{"message":{"role":"assistant","content":"Halo!"}}],"usage":{"prompt_tokens":12,"completion_tokens":3}}"#.data(using: .utf8)!)
        }
        var cfg = ProviderSettings().deepseek
        cfg.allowPaidUse = true
        let r = try await client.chat(.deepseek, cfg, messages: [ChatMessage(role: "user", content: "hai")])
        XCTAssertEqual(r.text, "Halo!")
        XCTAssertEqual(r.usage, TokenUsage(input: 12, output: 3))
        XCTAssertEqual(MockURLProtocol.lastRequest?.url?.absoluteString, "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(MockURLProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer test-key-123")
        let body = try JSONSerialization.jsonObject(with: MockURLProtocol.lastBody ?? Data()) as? [String: Any]
        XCTAssertEqual(body?["model"] as? String, "deepseek-flash")
    }

    func testPaidProviderNeedsConsent() async {
        let cfg = ProviderSettings().gemini // allowPaidUse = false
        do {
            _ = try await client.chat(.gemini, cfg, messages: [ChatMessage(role: "user", content: "x")])
            XCTFail("harus ditolak")
        } catch let e as ProviderError {
            if case .noConsent = e {} else { XCTFail("\(e)") }
        } catch { XCTFail("\(error)") }
    }

    func testGeminiRequestAndUsage() async throws {
        MockURLProtocol.handler = { _ in
            (200, #"{"candidates":[{"content":{"parts":[{"text":"Jakarta"}]}}],"usageMetadata":{"promptTokenCount":20,"candidatesTokenCount":2}}"#.data(using: .utf8)!)
        }
        var cfg = ProviderSettings().gemini
        cfg.allowPaidUse = true
        let r = try await client.chat(.gemini, cfg, messages: [ChatMessage(role: "system", content: "Kamu Laras"), ChatMessage(role: "user", content: "Ibu kota?")])
        XCTAssertEqual(r.text, "Jakarta")
        XCTAssertEqual(r.usage?.input, 20)
        XCTAssertTrue(MockURLProtocol.lastRequest?.url?.absoluteString.hasSuffix(":generateContent") ?? false)
        XCTAssertEqual(MockURLProtocol.lastRequest?.value(forHTTPHeaderField: "x-goog-api-key"), "test-key-123")
        let body = try JSONSerialization.jsonObject(with: MockURLProtocol.lastBody ?? Data()) as? [String: Any]
        XCTAssertNotNil(body?["systemInstruction"])
        XCTAssertEqual((body?["contents"] as? [Any])?.count, 1)
    }

    func testOllamaNeedsNoKey() async throws {
        let noKey = AIClient(session: client.session, apiKeyProvider: { _ in nil })
        MockURLProtocol.handler = { _ in (200, #"{"choices":[{"message":{"content":"ok"}}]}"#.data(using: .utf8)!) }
        var cfg = ProviderSettings().ollama
        cfg.model = "llama3.2"
        let r = try await noKey.chat(.ollama, cfg, messages: [ChatMessage(role: "user", content: "x")])
        XCTAssertEqual(r.text, "ok")
        XCTAssertNil(MockURLProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization"))
    }

    func testOpenClawUsesAgentAndSession() async throws {
        MockURLProtocol.handler = { _ in (200, #"{"choices":[{"message":{"content":"Tugas diterima"}}]}"#.data(using: .utf8)!) }
        var cfg = ProviderSettings().openclaw
        cfg.agentID = "kerja"
        let oc = OpenClawClient(ai: client)
        let r = try await oc.send("rangkum email", cfg: cfg, session: "abc")
        XCTAssertEqual(r.text, "Tugas diterima")
        XCTAssertEqual(MockURLProtocol.lastRequest?.url?.absoluteString, "http://127.0.0.1:18789/v1/chat/completions")
        XCTAssertEqual(MockURLProtocol.lastRequest?.value(forHTTPHeaderField: "x-openclaw-agent-id"), "kerja")
        let body = try JSONSerialization.jsonObject(with: MockURLProtocol.lastBody ?? Data()) as? [String: Any]
        XCTAssertEqual(body?["user"] as? String, "heylaras:abc")
        XCTAssertEqual(body?["model"] as? String, "openclaw/default")
    }

    func testHTTPErrorsAreReadable() async {
        MockURLProtocol.handler = { _ in (401, #"{"error":"bad key sk-abcdefghijklmnopqrst"}"#.data(using: .utf8)!) }
        var cfg = ProviderSettings().openai
        cfg.model = "x"; cfg.allowPaidUse = true
        do { _ = try await client.chat(.openai, cfg, messages: []); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("ditolak")) }
    }

    func testListModels() async throws {
        MockURLProtocol.handler = { _ in (200, #"{"data":[{"id":"b"},{"id":"a"}]}"#.data(using: .utf8)!) }
        let m = try await client.listModels(.openai, ProviderSettings().openai)
        XCTAssertEqual(m, ["a", "b"])
    }

    func testCostAndSpeakable() {
        var cfg = ProviderSettings().gemini
        cfg.priceInputPerMillion = 1; cfg.priceOutputPerMillion = 4
        XCTAssertEqual(CostEstimator.cost(TokenUsage(input: 1_000_000, output: 500_000), config: cfg), 3, accuracy: 1e-9)
        XCTAssertEqual(SpeakableText.clean("**Halo** _dunia_ `kode`"), "Halo _dunia_ kode")
        XCTAssertEqual(SpeakableText.clean("- satu\n- dua"), "satu\ndua")
    }
}

final class StoreTests: XCTestCase {
    func makeStore() throws -> LarasStore {
        let path = NSTemporaryDirectory() + "laras-test-\(UUID().uuidString).sqlite"
        return try LarasStore(path: path)
    }

    func testMemoryCRUDAndSearch() throws {
        let s = try makeStore()
        let id = try s.addMemory(MemoryItem(category: "Bisnis", content: "Toko buka jam 8 pagi"))
        try s.addMemory(MemoryItem(category: "Profil", content: "Nama saya Budi", pinned: true))
        XCTAssertEqual(try s.memories().count, 2)
        XCTAssertEqual(try s.memories().first?.pinned, true)
        XCTAssertEqual(try s.memories(search: "toko").count, 1)
        var m = try s.memories(search: "toko")[0]
        m.content = "Toko buka jam 7 pagi"
        try s.updateMemory(m)
        XCTAssertEqual(try s.memories(search: "jam 7").first?.id, id)
        let rel = try s.relevantMemories(for: "kapan toko buka?")
        XCTAssertTrue(rel.contains { $0.content.contains("Toko") })
        XCTAssertTrue(rel.contains { $0.pinned })
        try s.deleteMemory(id: id)
        XCTAssertEqual(try s.memories().count, 1)
    }

    func testSkills() throws {
        let s = try makeStore()
        try s.addSkill(Skill(name: "Laporan", triggers: "laporan bisnis, laporan omzet", instructions: "Ringkas omzet"))
        let sk = try s.skills()
        XCTAssertEqual(sk.count, 1)
        XCTAssertTrue(sk[0].matches("Tolong buat laporan bisnis minggu ini"))
        XCTAssertFalse(sk[0].matches("apa kabar"))
        var off = sk[0]; off.enabled = false
        try s.updateSkill(off)
        XCTAssertFalse(try s.skills()[0].matches("laporan bisnis"))
    }

    func testHistoryUsageWorkflowAndWipe() throws {
        let s = try makeStore()
        s.addTurn(session: "a", provider: "gemini", role: "user", text: "halo")
        s.addTurn(session: "a", provider: "gemini", role: "assistant", text: "hai")
        s.addUsage(provider: "gemini", model: "m", usage: TokenUsage(input: 10, output: 5), cost: 0.001)
        try s.addWorkflow(Workflow(name: "pagi", script: "buka Safari"))
        XCTAssertEqual(try s.turns(session: "a").count, 2)
        XCTAssertEqual(try s.usage().first?.inputTokens, 10)
        XCTAssertEqual(try s.workflows().first?.name, "pagi")
        try s.wipeAll()
        XCTAssertTrue(try s.turns().isEmpty)
        XCTAssertTrue(try s.usage().isEmpty)
        XCTAssertTrue(try s.workflows().isEmpty)
    }

    func testMemoryExchange() throws {
        let items = [MemoryItem(category: "Bisnis", content: "Target bulan ini 50 pelanggan", pinned: true), MemoryItem(category: "Profil", content: "Suka kopi tanpa gula")]
        let json = try MemoryExchange.exportJSON(items)
        XCTAssertEqual(try MemoryExchange.importJSON(json).count, 2)
        let md = MemoryExchange.exportMarkdown(items)
        let back = MemoryExchange.importMarkdown(md)
        XCTAssertEqual(back.count, 2)
        XCTAssertEqual(back.first { $0.category == "Bisnis" }?.pinned, true)
        let skills = [Skill(name: "A", triggers: "a", instructions: "b")]
        XCTAssertEqual(try MemoryExchange.importSkills(MemoryExchange.exportSkills(skills)).first?.name, "A")
    }
}

final class AutomationTests: XCTestCase {
    func testWorkflowParse() {
        let (steps, errors) = AutomationStep.parse("""
        # komentar
        buka Safari
        url youtube.com
        tunggu 2
        volume 30
        shortcut Mode Fokus
        ucapkan Siap
        """)
        XCTAssertTrue(errors.isEmpty)
        XCTAssertEqual(steps, [.openApp("Safari"), .openURL("https://youtube.com"), .wait(2), .volume(30), .shortcut("Mode Fokus"), .speak("Siap")])
        XCTAssertFalse(AutomationStep.parse("terbang ke bulan").errors.isEmpty)
        XCTAssertFalse(AutomationStep.parse("volume 200").errors.isEmpty)
    }

    func testConfirmationPolicy() {
        let p = AutomationPermissions()
        XCTAssertTrue(ConfirmationPolicy.requiresConfirmation(category: .shell, detail: "ls", permissions: p))
        XCTAssertTrue(ConfirmationPolicy.requiresConfirmation(category: .appleScript, detail: "x", permissions: p))
        XCTAssertTrue(ConfirmationPolicy.requiresConfirmation(category: .quitApp, detail: "Safari", permissions: p))
        XCTAssertFalse(ConfirmationPolicy.requiresConfirmation(category: .openApp, detail: "Safari", permissions: p))
        XCTAssertTrue(ConfirmationPolicy.requiresConfirmation(category: .shortcuts, detail: "Kirim Pesan", permissions: p))
        var trusted = p; trusted.trustedShortcuts = ["Mode Fokus", "Kirim Pesan"]
        XCTAssertFalse(ConfirmationPolicy.requiresConfirmation(category: .shortcuts, detail: "mode fokus", permissions: trusted))
        XCTAssertTrue(ConfirmationPolicy.requiresConfirmation(category: .shortcuts, detail: "Kirim Pesan", permissions: trusted), "menyebut kirim tetap dikonfirmasi")
        XCTAssertTrue(ConfirmationPolicy.requiresConfirmation(category: .openClaw, detail: "kirim email ke klien", permissions: p))
        XCTAssertFalse(ConfirmationPolicy.requiresConfirmation(category: .openClaw, detail: "rangkum dokumen", permissions: p))
        XCTAssertTrue(ConfirmationPolicy.isRiskyShell("sudo rm -rf /tmp/x"))
        XCTAssertFalse(ConfirmationPolicy.isRiskyShell("ls -la"))
        XCTAssertEqual(p.level(.shell), .deny, "terminal mati secara bawaan")
    }

    func testOpenClawConfigHints() {
        let cfg = """
        {
          // komentar json5
          gateway: {
            port: 19001,
            auth: { mode: "token", token: "rahasia" },
            http: { endpoints: { chatCompletions: { enabled: true } } },
          },
        }
        """
        let h = OpenClawDetector.readConfigHints(cfg)
        XCTAssertEqual(h.port, 19001)
        XCTAssertEqual(h.chatEnabled, true)
        XCTAssertEqual(h.authMode, "token")
    }

    func testProviderSettingsSubscript() {
        var ps = ProviderSettings()
        ps[.ollama]?.model = "llama3.2"
        XCTAssertEqual(ps.ollama.model, "llama3.2")
        XCTAssertNil(ps[.chatgpt])
        XCTAssertFalse(ps.gemini.allowPaidUse, "API berbayar tidak boleh aktif secara bawaan")
    }
}
