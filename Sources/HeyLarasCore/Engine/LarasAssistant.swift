import Foundation
import AppKit

/// Mode AI internal (Gemini, DeepSeek, OpenAI, Ollama, OpenClaw), perintah Mac,
/// memori, dan skill. Mode bawaan tetap ChatGPT Desktop Voice.
@MainActor
public final class LarasAssistant: ObservableObject {
    public unowned let engine: LarasEngine
    public let store: LarasStore?
    public let ai: AIClient
    public let openclaw: OpenClawClient
    public let automation = MacAutomation()
    public let listener = SpeechListener()

    @Published public private(set) var partialText = ""
    @Published public private(set) var lastReply = ""
    @Published public private(set) var history: [ChatMessage] = []
    @Published public private(set) var openClawStatus: OpenClawStatus?
    @Published public private(set) var lastOpenClawReport = ""
    @Published public private(set) var lastFileResults: [URL] = []
    @Published public private(set) var storeError: String?
    @Published public private(set) var inConversation = false
    /// Naik setiap kali isi database berubah, agar UI memuat ulang.
    @Published public private(set) var dataVersion = 0

    /// Diisi lapisan aplikasi: menampilkan dialog konfirmasi. (judul, rincian) -> setuju?
    public var confirm: ((String, String) async -> Bool)?

    private var loop: Task<Void, Never>?
    private var sessionID = UUID().uuidString
    private var cancelRequested = false

    public init(engine: LarasEngine, store: LarasStore? = nil) {
        self.engine = engine
        var st = store
        var err: String?
        if st == nil {
            do { st = try LarasStore() } catch {
                LarasLog.shared.error("store", "Database lokal gagal dibuka: \(error.localizedDescription)")
                err = error.localizedDescription
            }
        }
        self.store = st
        let client = AIClient()
        self.ai = client
        self.openclaw = OpenClawClient(ai: client)
        self.storeError = err
    }

    public func attach() {
        engine.extraCommandHandler = { [weak self] cmd in
            guard let self else { return false }
            return await self.handleStandalone(cmd)
        }
        engine.internalConversationHandler = { [weak self] first in
            await self?.startConversation(first: first)
        }
        engine.onReturnToStandby = { [weak self] in self?.cancel() }
        engine.hotKeyHandler = { [weak self] id in
            guard let self, id == 3 else { return }
            if self.inConversation {
                self.engine.speech.stop()
            } else {
                Task { await self.engine.execute(.chatGPTVoice) }
            }
        }
    }

    var settings: AppSettings { engine.settings }

    func touch() { dataVersion += 1 }

    // MARK: Kesiapan penyedia

    /// nil = siap. Selain itu alasan dalam bahasa sehari-hari.
    public func readiness(_ p: ProviderKind) -> String? {
        guard p != .chatgpt else { return nil }
        guard let cfg = settings.providers[p] else { return "Penyedia tidak dikenal." }
        if ai.requiresKey(p) {
            if !Keychain.has(p.rawValue) { return "API key \(p.label) belum diisi di halaman AI Provider." }
            if !cfg.allowPaidUse { return "\(p.label) memakai API berbayar dan belum Anda izinkan di halaman AI Provider." }
        }
        if cfg.model.isEmpty { return "Model \(p.label) belum dipilih." }
        return nil
    }

    // MARK: Perintah langsung (setelah wake word)

    func handleStandalone(_ cmd: LarasCommand) async -> Bool {
        switch cmd {
        case .chatGPTVoice, .skydive, .standby: return false
        case .askAI: return false // diarahkan mesin ke ChatGPT atau percakapan internal
        case .switchProvider(let p):
            engine.beginAction()
            let ok = await switchProvider(p)
            if ok && p != .chatgpt {
                await startConversation(first: nil, alreadyActive: true)
            } else {
                engine.endConversation(reason: nil)
            }
            return true
        case .openClaw(let task) where task == nil:
            engine.beginAction()
            if await switchProvider(.openclaw) { await startConversation(first: nil, alreadyActive: true) }
            else { engine.endConversation(reason: nil) }
            return true
        default:
            engine.beginAction()
            _ = await perform(cmd)
            engine.endConversation(reason: nil)
            return true
        }
    }

    @discardableResult
    func switchProvider(_ p: ProviderKind) async -> Bool {
        if p == .chatgpt {
            engine.settings.activeProvider = .chatgpt
            await say("Baik, kembali ke ChatGPT.")
            engine.addActivity("Provider: ChatGPT Desktop Voice", symbol: "arrow.triangle.swap")
            return true
        }
        if let problem = readiness(p) {
            await say(problem)
            return false
        }
        engine.settings.activeProvider = p
        engine.addActivity("Provider: \(p.label)", symbol: "arrow.triangle.swap")
        await say("Sekarang Laras memakai \(p.label).")
        return true
    }

    /// Menjalankan perintah Mac/memori/skill. Mengembalikan teks hasil yang sudah diucapkan.
    @discardableResult
    func perform(_ cmd: LarasCommand) async -> String {
        engine.setState(.executing)
        var result: MacAutomation.Outcome
        switch cmd {
        case .openApp(let n):
            guard await allowed(.openApp, n, "Buka aplikasi \(n)") else { return "" }
            result = await automation.openApp(n)
        case .quitApp(let n):
            guard await allowed(.quitApp, n, "Tutup aplikasi \(n)? Pekerjaan yang belum disimpan bisa hilang.") else { return "" }
            result = automation.quitApp(n)
        case .openWebsite(let u):
            guard await allowed(.website, u, "Buka \(u)") else { return "" }
            result = automation.openWebsite(u)
        case .searchFiles(let q):
            guard await allowed(.fileSearch, q, "Cari file \(q)") else { return "" }
            let (o, urls) = await automation.searchFiles(q)
            lastFileResults = urls
            if !urls.isEmpty { automation.revealInFinder(Array(urls.prefix(5))) }
            result = o
        case .createNote(let t):
            guard await allowed(.notes, t, "Buat catatan") else { return "" }
            result = automation.createNote(t)
        case .setVolume(let v):
            guard await allowed(.volume, "\(v)", "Atur volume") else { return "" }
            result = automation.setVolume(v)
        case .changeVolume(let d):
            guard await allowed(.volume, "\(d)", "Ubah volume") else { return "" }
            result = automation.changeVolume(d)
        case .mute:
            guard await allowed(.volume, "mute", "Bisukan suara") else { return "" }
            result = automation.setMuted(true)
        case .unmute:
            result = automation.setMuted(false)
        case .systemInfo(let k):
            guard await allowed(.systemInfo, k.rawValue, "Info sistem") else { return "" }
            result = automation.systemInfo(k)
        case .reminder(let text, let due):
            guard await allowed(.reminders, text, "Buat pengingat \(text)") else { return "" }
            result = await automation.addReminder(text, due: due)
        case .runShortcut(let n):
            guard await allowed(.shortcuts, n, "Jalankan Shortcut \"\(n)\"? Shortcut bisa melakukan tindakan apa pun yang diatur di dalamnya.") else { return "" }
            result = await automation.runShortcut(n)
        case .runWorkflow(let n):
            result = await runWorkflow(named: n)
        case .remember(let t):
            guard settings.memoryEnabled, let store else { result = .init(false, "Memori lokal tidak aktif."); break }
            do {
                try store.addMemory(MemoryItem(category: "Lainnya", content: t))
                touch()
                result = .init(true, "Baik, Laras ingat.")
            } catch { result = .init(false, "Gagal menyimpan memori.") }
        case .teachSkill(let trigger, let instr):
            guard let store else { result = .init(false, "Database lokal tidak tersedia."); break }
            let ok = await (confirm?("Simpan skill baru?", "Pemicu: \(trigger)\nInstruksi: \(instr)") ?? false)
            guard ok else { result = .init(false, "Skill tidak disimpan."); break }
            do {
                try store.addSkill(Skill(name: String(trigger.prefix(40)).capitalized, group: "Dari suara", triggers: trigger, instructions: instr))
                touch()
                result = .init(true, "Skill disimpan. Setiap kali Anda meminta \(trigger), Laras akan \(instr).")
            } catch { result = .init(false, "Skill gagal disimpan.") }
        case .openClaw(let task):
            let t = task ?? "Halo"
            guard await allowed(.openClaw, t, "Kirim tugas ke OpenClaw:\n\(t)") else { return "" }
            let text = await sendToOpenClaw(t, skills: [])
            return text
        case .switchProvider(let p):
            _ = await switchProvider(p)
            return ""
        default:
            return ""
        }
        engine.addActivity(result.message, symbol: result.ok ? "checkmark.circle" : "xmark.circle")
        await say(result.message)
        return result.message
    }

    /// Pemeriksaan izin + konfirmasi.
    func allowed(_ c: ActionCategory, _ detail: String, _ question: String) async -> Bool {
        if engine.isLocked {
            await say("Mac sedang terkunci. Tindakan ini menunggu sampai Mac dibuka.")
            return false
        }
        let perms = settings.automation
        if perms.level(c) == .deny {
            await say("\(c.label) dimatikan di Automation Manager.")
            return false
        }
        if ConfirmationPolicy.requiresConfirmation(category: c, detail: detail, permissions: perms) {
            engine.speech.speak("Perlu konfirmasi di layar.")
            let ok = await (confirm?("Konfirmasi Hey Laras", question) ?? false)
            if !ok { await say("Dibatalkan.") }
            return ok
        }
        return true
    }

    // MARK: Workflow

    public func runWorkflow(named name: String) async -> MacAutomation.Outcome {
        guard let store, let all = try? store.workflows() else { return .init(false, "Workflow tidak tersedia.") }
        let n = WakeWordMatcher.normalize(name)
        guard let wf = all.first(where: { $0.enabled && (WakeWordMatcher.normalize($0.name) == n || $0.triggers.split(separator: ",").contains { WakeWordMatcher.normalize(String($0)) == n }) })
                ?? all.first(where: { $0.enabled && WakeWordMatcher.normalize($0.name).contains(n) }) else {
            return .init(false, "Workflow \(name) tidak ditemukan.")
        }
        return await run(workflow: wf)
    }

    public func run(workflow wf: Workflow) async -> MacAutomation.Outcome {
        let (steps, errors) = AutomationStep.parse(wf.script)
        if !errors.isEmpty { return .init(false, "Workflow \(wf.name) bermasalah: \(errors.first!)") }
        let perms = settings.automation
        for s in steps where perms.level(s.category) == .deny {
            return .init(false, "Workflow \(wf.name) memakai \(s.category.label), yang dimatikan di Automation Manager.")
        }
        if engine.isLocked { return .init(false, "Mac terkunci; workflow tidak dijalankan.") }
        let needsConfirm = perms.level(.workflows) != .allow || steps.contains {
            ConfirmationPolicy.requiresConfirmation(category: $0.category, detail: $0.description, permissions: perms)
        }
        if needsConfirm {
            let ok = await (confirm?("Jalankan workflow \"\(wf.name)\"?", steps.map { "• " + $0.description }.joined(separator: "\n")) ?? false)
            guard ok else { return .init(false, "Workflow dibatalkan.") }
        }
        for s in steps {
            let o: MacAutomation.Outcome
            switch s {
            case .openApp(let a): o = await automation.openApp(a)
            case .quitApp(let a): o = automation.quitApp(a)
            case .openURL(let u): o = automation.openWebsite(u)
            case .shortcut(let n): o = await automation.runShortcut(n)
            case .wait(let sec): try? await Task.sleep(nanoseconds: UInt64(sec * 1e9)); o = .init(true, "")
            case .speak(let t): _ = await engine.speech.speakAndWait(t); o = .init(true, "")
            case .volume(let v): o = automation.setVolume(v)
            case .note(let t): o = automation.createNote(t)
            case .shell(let c): o = await automation.runShell(c)
            case .appleScript(let src): o = automation.runAppleScript(src)
            }
            if !o.ok { return .init(false, "Workflow \(wf.name) berhenti: \(o.message)") }
        }
        return .init(true, "Workflow \(wf.name) selesai.")
    }

    // MARK: Percakapan internal

    public func startConversation(first: String?, alreadyActive: Bool = false) async {
        let p = settings.activeProvider
        if p == .chatgpt { await engine.startChatGPTVoice(); return }
        if let problem = readiness(p) {
            engine.beginAction()
            await say(problem)
            engine.endConversation(reason: nil)
            return
        }
        if inConversation { return }
        inConversation = true
        cancelRequested = false
        sessionID = UUID().uuidString
        history = []
        engine.beginInternalConversation(label: p.label)
        defer {
            inConversation = false
            partialText = ""
        }
        var pending = first
        if pending == nil && !alreadyActive { await say("Ya?") }
        var silent = 0
        while !cancelRequested {
            let text: String
            if let q = pending, !q.trimmingCharacters(in: .whitespaces).isEmpty {
                text = q; pending = nil
            } else {
                engine.setState(.listening)
                do {
                    guard let heard = try await listener.listenOnce(listenOptions(), onPartial: { [weak self] t in self?.partialText = t }) else {
                        silent += 1
                        if silent >= max(1, settings.conversationSilenceTurns) { break }
                        continue
                    }
                    text = heard
                } catch {
                    await say("Pengenal ucapan bermasalah: \(error.localizedDescription)")
                    break
                }
                silent = 0
            }
            if cancelRequested { break }
            partialText = text
            if Self.isStop(text) { await say("Baik, sampai nanti."); break }
            let cmd = engine.parser.parse(text)
            switch cmd {
            case .standby: break
            case .askAI, .chatGPTVoice: break
            case .switchProvider(let np):
                _ = await switchProvider(np)
                if np == .chatgpt { cancelRequested = true }
                continue
            case .skydive:
                await say("Skydive ada di ChatGPT. Ucapkan Hey Laras, buka Skydive dari mode ChatGPT.")
                continue
            default:
                _ = await perform(cmd)
                continue
            }
            if cmd == .standby { break }
            await answer(text, provider: settings.activeProvider)
        }
        engine.endConversation(reason: "percakapan \(p.label) selesai")
    }

    public func cancel() {
        cancelRequested = true
        listener.cancel()
    }

    static func isStop(_ t: String) -> Bool {
        let s = WakeWordMatcher.normalize(t)
        return ["selesai", "sudah", "sudah cukup", "cukup", "stop", "berhenti", "terima kasih laras", "makasih laras", "sampai jumpa", "bye", "thats all", "that is all"].contains(s)
    }

    func listenOptions() -> SpeechListener.Options {
        var o = SpeechListener.Options()
        o.localeID = settings.sttLocale
        o.allowServer = settings.allowServerSpeech
        o.deviceUID = settings.inputDeviceUID.isEmpty ? nil : settings.inputDeviceUID
        o.voiceProcessing = settings.voiceProcessing
        o.endSilenceMs = settings.endOfSpeechMs
        o.sensitivity = settings.sensitivity
        o.noiseFloorDB = settings.calibratedNoiseFloorDB < 0 ? Float(settings.calibratedNoiseFloorDB) : nil
        return o
    }

    func answer(_ text: String, provider: ProviderKind) async {
        engine.setState(.thinking)
        let matched = ((try? store?.skills()) ?? []).filter { $0.matches(text) }
        // Skill otomatisasi: instruksinya adalah langkah workflow.
        if let auto = matched.first(where: { $0.permission == .macAutomation }) {
            let o = await run(workflow: Workflow(name: auto.name, script: auto.instructions))
            await say(o.message)
            return
        }
        if provider == .openclaw || matched.contains(where: { $0.permission == .openClaw }) {
            let reply = await sendToOpenClaw(text, skills: matched.map { $0.instructions })
            history.append(ChatMessage(role: "user", content: text))
            history.append(ChatMessage(role: "assistant", content: reply))
            return
        }
        guard let cfg = settings.providers[provider] else { return }
        let messages = buildMessages(for: text, skills: matched)
        do {
            let r = try await ai.chat(provider, cfg, messages: messages)
            let reply = r.text.isEmpty ? "Maaf, tidak ada jawaban." : r.text
            record(provider: provider, cfg: cfg, result: r, user: text, reply: reply)
            history.append(ChatMessage(role: "user", content: text))
            history.append(ChatMessage(role: "assistant", content: reply))
            if history.count > 20 { history.removeFirst(history.count - 20) }
            lastReply = reply
            await speakReply(SpeakableText.clean(reply))
        } catch {
            await say("Maaf, \(provider.label) gagal menjawab. \(error.localizedDescription)")
        }
    }

    func buildMessages(for text: String, skills: [Skill]) -> [ChatMessage] {
        var system = settings.providers.systemPrompt
        if settings.memoryEnabled, let mems = try? store?.relevantMemories(for: text), !mems.isEmpty {
            system += "\n\nYang kamu ingat tentang pengguna (dari memori lokal):\n" + mems.map { "- [\($0.category)] \($0.content)" }.joined(separator: "\n")
        }
        let answerSkills = skills.filter { $0.permission == .answerOnly }
        if !answerSkills.isEmpty {
            system += "\n\nSkill yang berlaku untuk permintaan ini:\n" + answerSkills.map { "- \($0.name): \($0.instructions)" }.joined(separator: "\n")
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "id_ID"); f.dateFormat = "EEEE, d MMMM yyyy HH.mm"
        system += "\n\nWaktu sekarang: \(f.string(from: Date()))."
        return [ChatMessage(role: "system", content: system)] + history.suffix(10) + [ChatMessage(role: "user", content: text)]
    }

    func record(provider: ProviderKind, cfg: ProviderConfig, result: ChatResult, user: String, reply: String) {
        if let u = result.usage {
            store?.addUsage(provider: provider.rawValue, model: result.model, usage: u, cost: CostEstimator.cost(u, config: cfg))
        }
        if settings.historyEnabled {
            store?.addTurn(session: sessionID, provider: provider.rawValue, role: "user", text: user)
            store?.addTurn(session: sessionID, provider: provider.rawValue, role: "assistant", text: reply)
        }
        touch()
    }

    func sendToOpenClaw(_ text: String, skills: [String]) async -> String {
        engine.setState(.executing)
        if engine.settings.openClawSession.isEmpty { engine.settings.openClawSession = UUID().uuidString }
        do {
            let r = try await openclaw.send(text, cfg: settings.providers.openclaw, session: engine.settings.openClawSession, skillInstructions: skills)
            let reply = r.text.isEmpty ? "OpenClaw tidak memberi jawaban." : r.text
            lastOpenClawReport = reply
            record(provider: .openclaw, cfg: settings.providers.openclaw, result: r, user: text, reply: reply)
            engine.addActivity("OpenClaw menjawab", symbol: "tray.and.arrow.down")
            let spoken = SpeakableText.clean(reply)
            await speakReply(spoken.count > 700 ? String(spoken.prefix(700)) + "… Laporan lengkap ada di halaman OpenClaw." : spoken)
            return reply
        } catch {
            let msg = "OpenClaw gagal: \(error.localizedDescription)"
            lastOpenClawReport = msg
            await say(msg)
            return msg
        }
    }

    // MARK: Suara

    func say(_ text: String) async {
        guard !text.isEmpty else { return }
        engine.setState(.speaking)
        _ = await engine.speech.speakAndWait(text)
    }

    func speakReply(_ text: String) async {
        engine.setState(.speaking)
        if settings.bargeIn {
            listener.startBargeInMonitor(deviceUID: settings.inputDeviceUID.isEmpty ? nil : settings.inputDeviceUID,
                                         voiceProcessing: true, noiseFloorDB: nil) { [weak self] in
                self?.engine.speech.stop()
                self?.engine.addActivity("Disela pengguna", symbol: "hand.raised")
            }
            _ = await engine.speech.speakAndWait(text)
            listener.stopBargeInMonitor()
        } else {
            _ = await engine.speech.speakAndWait(text)
        }
    }

    // MARK: Uji dari UI

    public func testProvider(_ p: ProviderKind) async -> String {
        guard let cfg = settings.providers[p] else { return "?" }
        do {
            let models = try await ai.listModels(p, cfg)
            return "Terhubung. \(models.count) model tersedia." + (models.isEmpty ? "" : " Contoh: \(models.prefix(5).joined(separator: ", "))")
        } catch { return "Gagal: \(error.localizedDescription)" }
    }

    public func models(_ p: ProviderKind) async -> [String] {
        guard let cfg = settings.providers[p] else { return [] }
        return (try? await ai.listModels(p, cfg)) ?? []
    }

    /// Satu pertanyaan uji ke penyedia (memakai token bila penyedia berbayar).
    public func ask(_ text: String, provider: ProviderKind, skills: [Skill] = []) async -> String {
        if provider == .openclaw {
            do { return try await openclaw.send(text, cfg: settings.providers.openclaw, session: "uji", skillInstructions: skills.map { $0.instructions }).text }
            catch { return "Gagal: \(error.localizedDescription)" }
        }
        guard let cfg = settings.providers[provider] else { return "?" }
        do {
            let r = try await ai.chat(provider, cfg, messages: buildMessages(for: text, skills: skills))
            record(provider: provider, cfg: cfg, result: r, user: text, reply: r.text)
            return r.text
        } catch { return "Gagal: \(error.localizedDescription)" }
    }

    public func testSkill(_ s: Skill, input: String) async -> String {
        switch s.permission {
        case .macAutomation:
            let (steps, errors) = AutomationStep.parse(s.instructions)
            if !errors.isEmpty { return "Langkah tidak valid: \(errors.joined(separator: "; "))" }
            return "Skill ini akan menjalankan (dengan konfirmasi):\n" + steps.map { "• " + $0.description }.joined(separator: "\n")
        case .openClaw:
            return await ask(input, provider: .openclaw, skills: [s])
        case .answerOnly:
            let p = settings.activeProvider != .chatgpt ? settings.activeProvider
                : ([ProviderKind.ollama, .gemini, .deepseek, .openai].first { readiness($0) == nil } ?? .chatgpt)
            guard p != .chatgpt else { return "Belum ada AI provider yang siap. Atur Gemini, DeepSeek, OpenAI, atau Ollama di halaman AI Provider." }
            return "[\(p.label)] " + (await ask(input, provider: p, skills: [s]))
        }
    }

    public func refreshOpenClaw() async {
        var st = await OpenClawDetector.detect()
        if let port = st.configPort, settings.providers.openclaw.baseURL == "http://127.0.0.1:18789/v1", port != 18789 {
            engine.settings.providers.openclaw.baseURL = "http://127.0.0.1:\(port)/v1"
        }
        let check = await openclaw.checkGateway(settings.providers.openclaw)
        st.gatewayReachable = check.ok
        st.gatewayMessage = check.message
        st.agents = check.agents
        openClawStatus = st
    }

    // MARK: Hapus semua data

    public func wipeAllData() {
        cancel()
        try? store?.wipeAll()
        Keychain.deleteAll()
        UserDefaults.standard.removeObject(forKey: SettingsStore.key)
        LarasLog.shared.clear()
        engine.settings = AppSettings()
        history = []
        lastReply = ""
        lastOpenClawReport = ""
        touch()
        engine.addActivity("Semua data lokal Hey Laras dihapus", symbol: "trash")
    }
}
