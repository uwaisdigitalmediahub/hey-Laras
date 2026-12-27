import Foundation
import AppKit
import AVFoundation
import Combine

/// Level mikrofon untuk tampilan.
public final class LevelMeter: ObservableObject, @unchecked Sendable {
    @Published public var level: Float = -120 {
        didSet {
            lastLevel = level
            history.append(level)
            if history.count > 32 { history.removeFirst(history.count - 32) }
        }
    }
    public private(set) var history: [Float] = Array(repeating: -120, count: 32)
    @Published public var threshold: Float = -50
    /// Diisi jumlah tampilan yang sedang terlihat.
    public var visibleViews = 0
    public var forceUpdates = false
    public var lastLevel: Float = -120
    public var isVisible: Bool { visibleViews > 0 || forceUpdates }
    public init() {}
}

public struct ActivityItem: Identifiable, Sendable {
    public let id = UUID()
    public let date: Date
    public let text: String
    public let symbol: String
}

/// Otak Hey Laras: menghubungkan mikrofon, wake word, ChatGPT, dan pemulihan otomatis.
@MainActor
public final class LarasEngine: ObservableObject {
    // MARK: Status yang tampil di UI
    @Published public private(set) var state: LarasState = .paused
    /// Level mikrofon untuk visualizer. Objek terpisah agar hanya visualizer yang digambar ulang,
    /// dan hanya diperbarui saat ada jendela yang menampilkannya (hemat CPU).
    public let meter = LevelMeter()
    @Published public private(set) var micName: String = ""
    @Published public private(set) var isCapturing = false
    @Published public private(set) var isLocked = false
    @Published public private(set) var screensAsleep = false
    @Published public private(set) var cpuPercent: Double = 0
    @Published public private(set) var memoryMB: Double = 0
    @Published public private(set) var activity: [ActivityItem] = []
    @Published public private(set) var statusDetail: String = ""
    @Published public private(set) var lastError: String?
    @Published public private(set) var lastFailureSteps: [String] = []
    @Published public private(set) var lastLatency: Double?
    @Published public private(set) var conversationVerified = false
    @Published public private(set) var chatgptInfo = ChatGPTController.Installation(installed: false, path: "", version: "", running: false, urlSchemes: [])
    @Published public private(set) var inputDevices: [AudioDevice] = []
    @Published public private(set) var isCalibrating = false

    // Mode uji wake word: deteksi tidak membuka ChatGPT.
    @Published public var testMode = false { didSet { if !testMode { testTranscript = "" } } }
    @Published public private(set) var testTranscript = ""
    @Published public private(set) var testHits: [String] = []
    @Published public private(set) var testSessions = 0

    @Published public var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            SettingsStore.save(settings)
            applySettings(old: oldValue)
        }
    }

    // MARK: Komponen
    public let capture = AudioCapture()
    public let detector: WakeWordDetector
    public let chatgpt: ChatGPTController
    public let power = PowerManager()
    public let speech = SpeechOutput()
    public let parser = CommandParser()
    private var events: SystemEventMonitor?
    private var deviceMonitor: AudioDevices.Monitor?
    private let stats = ProcessStats()
    private var timers: [Timer] = []
    private var conversationTask: Task<Void, Never>?
    private var restartWork: DispatchWorkItem?
    private var pendingWhileLocked: (LarasCommand, Date)?
    private var wantListening = false
    private var conversationStart: Date?
    private var started = false
    private var watchdogFailures = 0
    private var nextWatchdogAttempt = Date.distantPast
    /// Bila true (mis. mode CI), aplikasi tidak meminta izin atau membuka mikrofon.
    public var safeMode = false

    /// Penangan perintah tambahan (diisi modul lain, mis. AI provider dan otomatisasi Mac).
    /// Mengembalikan true bila perintah sudah ditangani.
    public var extraCommandHandler: ((LarasCommand) async -> Bool)?
    /// Percakapan mode AI internal (diisi LarasAssistant). Argumen = pertanyaan pertama (boleh nil).
    public var internalConversationHandler: ((String?) async -> Void)?
    /// Dipanggil saat pengguna meminta kembali ke standby / menghentikan semua.
    public var onReturnToStandby: (() -> Void)?

    public init(settings: AppSettings = SettingsStore.load()) {
        self.settings = settings
        self.detector = WakeWordDetector()
        self.chatgpt = ChatGPTController(config: settings.chatgpt)
        speech.languageCode = settings.ttsLanguage
        speech.voiceIdentifier = settings.ttsVoiceID
        speech.rate = Float(settings.ttsRate)
        speech.volume = Float(settings.ttsVolume)
        chatgpt.onConnecting = { [weak self] in self?.setState(.connecting) }
    }

    // MARK: Mulai

    public func start() {
        guard !started else { return }
        started = true
        refreshDevices()
        refreshChatGPTInfo()
        LarasLog.shared.info("app", "Hey Laras dimulai (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))")

        let ev = SystemEventMonitor()
        ev.onLockChange = { [weak self] locked in self?.lockChanged(locked) }
        ev.onWillSleep = { [weak self] in self?.willSleep() }
        ev.onDidWake = { [weak self] in self?.didWake() }
        ev.onScreensSleep = { [weak self] asleep in
            self?.screensAsleep = asleep
            LarasLog.shared.info("power", asleep ? "Layar mati; Hey Laras tetap mendengarkan" : "Layar menyala")
        }
        events = ev
        isLocked = ev.isLocked

        deviceMonitor = AudioDevices.Monitor { [weak self] in
            MainActor.assumeIsolated { self?.devicesChanged() }
        }

        detector.onLevel = { [weak self] level, th in
            guard let m = self?.meter, m.isVisible else { return }
            m.level = level; m.threshold = th
        }
        detector.onSessionChange = { [weak self] active in self?.sessionChanged(active) }
        detector.onTranscript = { [weak self] text, _ in
            guard let self, self.testMode else { return }
            self.testTranscript = text
        }
        detector.onWake = { [weak self] m in self?.wakeDetected(m) }
        detector.onError = { [weak self] msg in
            guard let self else { return }
            if msg == WakeWordDetector.dictationDisabledMessage {
                self.fail(msg, steps: ["Buka Pengaturan Sistem > Keyboard > Dikte, lalu nyalakan Dikte (bahasa Indonesia atau Inggris).",
                                       "Pengenalan tetap berjalan lokal di Mac; Hey Laras meminta pengenalan on-device.",
                                       "Kembali ke Hey Laras dan tekan Start Listening."])
            } else {
                self.addActivity(msg, symbol: "exclamationmark.triangle")
            }
        }
        capture.onConfigurationChange = { [weak self] in self?.audioConfigurationChanged() }

        registerHotKeys()
        power.setPreventSleep(settings.alwaysOn)

        let statsTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStats() }
        }
        statsTimer.tolerance = 1
        let watchdog = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchdogTick() }
        }
        watchdog.tolerance = 3
        timers = [statsTimer, watchdog]

        if settings.listenOnLaunch && !safeMode {
            Task { await self.startListening() }
        } else {
            setState(.paused)
        }
    }

    // MARK: Mendengarkan

    public func startListening() async {
        wantListening = true
        if safeMode { setState(.paused); return }
        if Permissions.microphone == .notDetermined { _ = await Permissions.requestMicrophone() }
        guard Permissions.microphone == .granted else {
            fail("Izin mikrofon belum diberikan.", steps: ["Buka Pengaturan Sistem > Privasi & Keamanan > Mikrofon, lalu nyalakan Hey Laras."])
            return
        }
        if Permissions.speech == .notDetermined { _ = await Permissions.requestSpeech() }
        guard Permissions.speech == .granted else {
            fail("Izin Pengenalan Ucapan belum diberikan (dipakai untuk wake word lokal).",
                 steps: ["Buka Pengaturan Sistem > Privasi & Keamanan > Pengenalan Ucapan, lalu nyalakan Hey Laras."])
            return
        }
        let locale = effectiveLocale()
        detector.config = WakeWordDetector.Config(localeID: locale, matcher: settings.matcher,
                                                  cooldownSeconds: settings.cooldownSeconds, commandGraceMs: settings.commandGraceMs)
        do {
            try detector.prepare()
        } catch {
            fail(error.localizedDescription, steps: ["Buka halaman Wake Word dan pilih bahasa pengenalan yang berlabel 'lokal'."])
            return
        }
        detector.languageModel = settings.customLanguageModel
            ? await WakeLanguageModel.prepare(localeID: locale, customPhrase: settings.customWakeWord) : nil
        // Model bahasa khusus "Laras" tidak bisa dibuat untuk id-ID di macOS. Di uji audio sintetis,
        // en-US dengan model khusus paling akurat (38/45, juga untuk suara Indonesia Damayanti 9/9),
        // jadi bila bahasa pilihan gagal dan pilihan otomatis aktif, wake word memakai en-US + model khusus.
        if detector.languageModel == nil, settings.customLanguageModel, settings.autoLocaleFallback,
           locale != "en-US", WakeWordDetector.status(localeID: "en-US").onDevice,
           let lm = await WakeLanguageModel.prepare(localeID: "en-US", customPhrase: settings.customWakeWord) {
            detector.config = WakeWordDetector.Config(localeID: "en-US", matcher: settings.matcher,
                                                      cooldownSeconds: settings.cooldownSeconds, commandGraceMs: settings.commandGraceMs)
            do {
                try detector.prepare()
                detector.languageModel = lm
                if activeLocale != "en-US" {
                    LarasLog.shared.info("wake", "Model khusus \(locale) tidak tersedia; wake word memakai en-US dengan model khusus \"Laras\"")
                }
                activeLocale = "en-US"
            } catch {
                detector.config = WakeWordDetector.Config(localeID: locale, matcher: settings.matcher,
                                                          cooldownSeconds: settings.cooldownSeconds, commandGraceMs: settings.commandGraceMs)
                try? detector.prepare()
            }
        }
        languageModelActive = detector.languageModel != nil
        if settings.calibratedNoiseFloorDB < 0 { detector.setNoiseFloor(Float(settings.calibratedNoiseFloorDB)) }
        let det = detector
        capture.onBuffer = { buffer in det.process(buffer) }
        do {
            let uid = settings.inputDeviceUID.isEmpty || settings.inputDeviceUID == unstableDeviceUID ? nil : settings.inputDeviceUID
            try capture.start(deviceUID: uid, voiceProcessing: settings.voiceProcessing)
        } catch {
            fail("Mikrofon tidak bisa dibuka: \(error.localizedDescription)", steps: ["Cek mikrofon di halaman Mikrofon. Kalau memakai webcam USB, cabut lalu colokkan lagi."])
            return
        }
        detector.resume()
        micName = capture.activeDeviceName
        inputSignature = LarasEngine.signature()
        isCapturing = true
        watchdogFailures = 0
        nextWatchdogAttempt = .distantPast
        lastError = nil
        lastFailureSteps = []
        setState(.standby)
    }

    @Published public private(set) var activeLocale: String = ""
    @Published public private(set) var languageModelActive = false

    /// Bahasa pengenalan yang benar-benar dipakai. Bila bahasa pilihan tidak tersedia secara lokal
    /// dan "pilih otomatis" aktif, dipakai bahasa lokal lain (id-ID, en-ID, en-US). Tidak pernah memakai server.
    public func effectiveLocale() -> String {
        let wanted = settings.recognitionLocale
        if WakeWordDetector.status(localeID: wanted).onDevice || !settings.autoLocaleFallback { activeLocale = wanted; return wanted }
        let local = WakeWordDetector.onDeviceLocales()
        for c in ["id-ID", "en-US", "en-ID", "en-GB", "ms-MY"] where local.contains(c) {
            if activeLocale != c { LarasLog.shared.warn("wake", "Bahasa \(wanted) tidak tersedia lokal; memakai \(c)") }
            activeLocale = c
            return c
        }
        activeLocale = local.first ?? wanted
        return activeLocale
    }

    /// Melepas mikrofon sepenuhnya (dipakai saat ChatGPT Voice aktif, agar tidak rebutan mikrofon).
    public func releaseMicrophone() {
        detector.pause()
        capture.stop()
        isCapturing = false
        meter.level = -120
    }

    public func stopListening() {
        wantListening = false
        releaseMicrophone()
    }

    private func sessionChanged(_ active: Bool) {
        if testMode && active { testSessions += 1 }
        switch state {
        case .standby where active: setState(.listening)
        case .listening where !active: setState(.standby)
        default: break
        }
    }

    // MARK: Wake word

    private func wakeDetected(_ m: WakeMatch) {
        if testMode {
            let rest = m.remainder.isEmpty ? "" : " + \"\(m.remainder)\""
            testHits.insert("\(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium))  \(m.phrase)\(rest)  (skor \(String(format: "%.2f", m.score)))", at: 0)
            if testHits.count > 30 { testHits.removeLast() }
            if settings.activationSound { NSSound(named: "Tink")?.play() }
            return
        }
        guard state.allowsWakeWord else { return }
        setState(.wakeWordDetected)
        if settings.activationSound { NSSound(named: "Tink")?.play() }
        let cmd = parser.parse(m.remainder)
        addActivity("\(m.phrase) terdengar" + (m.remainder.isEmpty ? "" : ": \(m.remainder)"), symbol: "ear")
        Task { await self.execute(cmd, wakeTime: Date()) }
    }

    /// Menjalankan perintah dari suara, menu bar, atau tombol.
    public func execute(_ cmd: LarasCommand, wakeTime: Date = Date()) async {
        if isLocked, cmd != .standby {
            pendingWhileLocked = (cmd, Date())
            addActivity("Mac terkunci; permintaan disimpan sementara", symbol: "lock")
            if settings.spokenFeedback { speech.speak("Mac masih terkunci. Buka kuncinya dulu ya, nanti Laras lanjutkan.") }
            if isCapturing { setState(.standby) }
            return
        }
        switch cmd {
        case .standby:
            returnToStandby()
        case .skydive:
            await startSkydive()
        case .chatGPTVoice:
            if settings.activeProvider != .chatgpt, let h = internalConversationHandler { await h(nil); return }
            await startChatGPTVoice(wakeTime: wakeTime)
        default:
            if let h = extraCommandHandler, await h(cmd) { return }
            if case .askAI(let q) = cmd, settings.activeProvider != .chatgpt, let h = internalConversationHandler { await h(q); return }
            await startChatGPTVoice(wakeTime: wakeTime)
        }
    }

    // MARK: ChatGPT Voice

    public func startChatGPTVoice(wakeTime: Date = Date(), forceTarget: ChatGPTTarget? = nil) async {
        if state == .conversationActive || state == .launching || state == .connecting {
            chatgpt.runningApp?.activate(options: [.activateAllWindows])
            return
        }
        setState(.launching)
        releaseMicrophone()
        chatgpt.config = settings.chatgpt
        let outcome = await chatgpt.startVoice(forceTarget: forceTarget)
        refreshChatGPTInfo()
        switch outcome {
        case .verified(let method):
            conversationVerified = true
            lastLatency = Date().timeIntervalSince(wakeTime)
            addActivity("ChatGPT Voice aktif lewat \(method) (\(String(format: "%.1f", lastLatency ?? 0)) dtk)", symbol: "waveform")
            beginConversation(verified: true)
        case .alreadyActive:
            conversationVerified = true
            addActivity("ChatGPT Voice sudah berjalan; tidak membuka percakapan kedua", symbol: "waveform")
            beginConversation(verified: true)
        case .pressedUnverified(let method):
            conversationVerified = false
            lastLatency = Date().timeIntervalSince(wakeTime)
            statusDetail = "Tombol Voice sudah ditekan (\(method)), tetapi Laras belum bisa memastikan percakapan aktif."
            addActivity("Tombol Voice ditekan, status belum terverifikasi", symbol: "questionmark.circle")
            beginConversation(verified: false)
        case .failed(let reason, let steps):
            fail(reason, steps: steps)
            if settings.spokenFeedback { speech.speak("Maaf, ChatGPT Voice belum bisa dinyalakan. Lihat penyebabnya di dashboard Hey Laras.") }
            scheduleRestart(after: 6, reason: "setelah gagal membuka ChatGPT")
        }
    }

    public func startSkydive() async {
        guard settings.skydiveEnabled else {
            addActivity("Skydive diminta, tetapi belum diaktifkan di pengaturan", symbol: "exclamationmark.circle")
            if settings.spokenFeedback { speech.speak("Skydive belum diaktifkan. Nyalakan dulu di halaman Skydive.") }
            if wantListening && !isCapturing { await startListening() }
            return
        }
        setState(.launching)
        releaseMicrophone()
        chatgpt.config = settings.chatgpt
        let outcome = await chatgpt.startSkydive(shortcut: settings.skydiveShortcut, sidebarLabel: settings.skydiveSidebar)
        switch outcome {
        case .failed(let reason, let steps):
            fail(reason, steps: steps)
            scheduleRestart(after: 6, reason: "setelah Skydive gagal")
        default:
            addActivity("Perintah Skydive dikirim (statusnya tidak bisa diverifikasi otomatis)", symbol: "hand.point.up.left")
            conversationVerified = false
            statusDetail = "Skydive dibuka. Tekan Return to Standby setelah selesai."
            beginConversation(verified: false)
        }
    }

    private func beginConversation(verified: Bool) {
        setState(.conversationActive)
        conversationStart = Date()
        conversationTask?.cancel()
        let autoMinutes = settings.autoStandbyMinutes
        conversationTask = Task { [weak self] in
            var seenActive = verified
            var inactiveCount = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, !Task.isCancelled else { return }
                guard self.state == .conversationActive else { return }
                if !self.chatgpt.isTargetRunning {
                    self.conversationEnded(reason: "ChatGPT ditutup")
                    return
                }
                if let start = self.conversationStart, autoMinutes > 0, Date().timeIntervalSince(start) > autoMinutes * 60 {
                    self.conversationEnded(reason: "batas waktu \(Int(autoMinutes)) menit")
                    return
                }
                if let active = self.chatgpt.isVoiceActive() {
                    if active { seenActive = true; inactiveCount = 0; if !self.conversationVerified { self.conversationVerified = true; self.statusDetail = "" } }
                    else if seenActive { inactiveCount += 1 }
                    if inactiveCount >= 2 {
                        self.conversationEnded(reason: "Voice di ChatGPT sudah diakhiri")
                        return
                    }
                }
            }
        }
    }

    /// Mulai tindakan singkat (perintah Mac): mikrofon dilepas.
    public func beginAction() {
        setState(.executing)
        releaseMicrophone()
    }

    /// Mulai percakapan mode AI internal: mikrofon wake word dilepas.
    public func beginInternalConversation(label: String) {
        conversationTask?.cancel(); conversationTask = nil
        releaseMicrophone()
        setState(.conversationActive)
        conversationStart = Date()
        conversationVerified = true
        addActivity("Percakapan dengan \(label) dimulai", symbol: "bubble.left.and.bubble.right")
    }

    /// Selesai tindakan / percakapan internal: kembali mendengarkan wake word.
    public func endConversation(reason: String?) {
        conversationEnded(reason: reason)
    }

    private func conversationEnded(reason: String?) {
        conversationTask?.cancel(); conversationTask = nil
        setState(.conversationEnded)
        if let reason { addActivity("Percakapan selesai (\(reason))", symbol: "checkmark.circle") }
        statusDetail = ""
        detector.markActivated()
        if wantListening {
            scheduleRestart(after: settings.resumeDelaySeconds, reason: "kembali ke standby")
        } else {
            setState(.paused)
        }
    }

    /// Kembali ke standby: akhiri Voice bila bisa, lalu dengarkan wake word lagi.
    public func returnToStandby() {
        onReturnToStandby?()
        let wasConversation = state == .conversationActive || state == .thinking || state == .speaking || state == .executing
        conversationTask?.cancel(); conversationTask = nil
        speech.stop()
        if wasConversation && settings.activeProvider == .chatgpt { _ = chatgpt.endVoice() }
        statusDetail = ""
        addActivity("Kembali ke standby", symbol: "arrow.uturn.backward.circle")
        if wasConversation { setState(.conversationEnded) }
        wantListening = true
        scheduleRestart(after: wasConversation ? settings.resumeDelaySeconds : 0.1, reason: "standby")
    }

    /// Hentikan semua aktivitas: mikrofon dilepas dan Laras berhenti mendengarkan.
    public func stopAll() {
        onReturnToStandby?()
        conversationTask?.cancel(); conversationTask = nil
        restartWork?.cancel()
        speech.stop()
        stopListening()
        pendingWhileLocked = nil
        statusDetail = ""
        setState(.paused)
        addActivity("Semua aktivitas dihentikan", symbol: "stop.circle")
    }

    public func toggleMute() {
        if state == .muted {
            Task { await startListening() }
            addActivity("Mikrofon dinyalakan", symbol: "mic")
        } else {
            conversationTask?.cancel()
            stopListening()
            setState(.muted)
            addActivity("Mikrofon dibisukan", symbol: "mic.slash")
        }
    }

    // MARK: Kalibrasi

    /// Mengukur kebisingan ruangan selama beberapa detik. Pengguna diminta diam.
    public func calibrate(seconds: Double = 3) async -> String {
        if !isCapturing { await startListening() }
        guard isCapturing else { return "Mikrofon belum aktif." }
        isCalibrating = true
        meter.forceUpdates = true
        defer { isCalibrating = false; meter.forceUpdates = false }
        var samples: [Float] = []
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            try? await Task.sleep(nanoseconds: 100_000_000)
            samples.append(meter.lastLevel)
        }
        let valid = samples.filter { $0 > -119 }.sorted()
        guard !valid.isEmpty else { return "Tidak ada audio dari mikrofon. Cek perangkat yang dipilih." }
        let median = valid[valid.count / 2]
        settings.calibratedNoiseFloorDB = Double(median)
        detector.setNoiseFloor(median)
        let advice: String
        switch median {
        case ..<(-60): advice = "Ruangan sangat sunyi. Sensitivitas sedang (0,4–0,5) sudah cukup."
        case ..<(-45): advice = "Ruangan normal. Sensitivitas 0,5 disarankan."
        case ..<(-35): advice = "Ruangan cukup bising. Naikkan sensitivitas ke 0,6–0,7 dan dekatkan mikrofon."
        default: advice = "Sangat bising. Aktifkan peredam bising dan dekatkan mikrofon."
        }
        return String(format: "Kebisingan ruangan: %.0f dBFS. ", median) + advice
    }

    // MARK: Peristiwa sistem

    private func lockChanged(_ locked: Bool) {
        isLocked = locked
        LarasLog.shared.info("system", locked ? "Mac terkunci" : "Mac dibuka")
        if !locked, let (cmd, at) = pendingWhileLocked {
            pendingWhileLocked = nil
            if Date().timeIntervalSince(at) <= settings.lockedRequestMinutes * 60 {
                addActivity("Melanjutkan permintaan setelah Mac dibuka", symbol: "lock.open")
                Task { await self.execute(cmd) }
            }
        }
    }

    private func willSleep() {
        LarasLog.shared.info("power", "Mac akan tidur; mikrofon dilepas")
        if isCapturing { releaseMicrophone() }
    }

    private func didWake() {
        LarasLog.shared.info("power", "Mac bangun dari tidur")
        isLocked = SystemEventMonitor.currentlyLocked()
        if wantListening { scheduleRestart(after: 2.5, reason: "Mac bangun dari tidur") }
    }

    private var inputSignature = ""

    static func signature() -> String {
        let ins = AudioDevices.inputs().filter { !$0.name.hasPrefix("CADefaultDeviceAggregate") && $0.transport != "Agregat" }.map { $0.uid }.sorted()
        return ins.joined(separator: ",") + "|" + "\(AudioDevices.defaultInputID())"
    }

    private func devicesChanged() {
        refreshDevices()
        let sig = LarasEngine.signature()
        // Abaikan perangkat agregat sementara yang dibuat macOS saat mikrofon dibuka.
        guard sig != inputSignature else { return }
        inputSignature = sig
        if wantListening && isCapturing && state.allowsWakeWord {
            scheduleRestart(after: 1.0, reason: "daftar mikrofon berubah")
        }
    }

    private var configChangeTimes: [Date] = []
    /// Mikrofon yang membuat konfigurasi audio terus berubah; untuk sementara memakai mikrofon default.
    @Published public private(set) var unstableDeviceUID = ""

    private func audioConfigurationChanged() {
        let now = Date()
        configChangeTimes = configChangeTimes.filter { now.timeIntervalSince($0) < 20 } + [now]
        if configChangeTimes.count >= 4, !settings.inputDeviceUID.isEmpty, unstableDeviceUID != settings.inputDeviceUID {
            // Memilih mikrofon selain default kadang memicu perubahan konfigurasi tiap kali dibuka
            // (berulang terus). Pakai mikrofon default sistem agar wake word tetap berjalan.
            unstableDeviceUID = settings.inputDeviceUID
            configChangeTimes = []
            LarasLog.shared.warn("audio", "Mikrofon pilihan terus memicu perubahan audio; memakai mikrofon default sistem")
            addActivity("Mikrofon pilihan tidak stabil; Laras memakai mikrofon default sistem", symbol: "exclamationmark.triangle")
            scheduleRestart(after: 1.0, reason: "mikrofon pilihan tidak stabil")
            return
        }
        // Tunggu sedikit lebih lama bila perubahan beruntun, agar tidak menyala ulang tiap detik.
        let delay = configChangeTimes.count >= 2 ? 3.0 : 1.0
        scheduleRestart(after: delay, reason: "perangkat audio berubah")
    }

    private func scheduleRestart(after seconds: Double, reason: String) {
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                guard self.state.allowsWakeWord || self.state == .conversationEnded || self.state.isError || self.state == .wakeWordDetected else { return }
                guard self.wantListening else { return }
                LarasLog.shared.info("audio", "Menyalakan ulang pendengaran (\(reason))")
                self.releaseMicrophone()
                await self.startListening()
            }
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func watchdogTick() {
        guard wantListening, !safeMode else { return }
        let shouldListen = state == .standby || state == .listening || state.isError
        guard shouldListen, !isCapturing || capture.engine?.isRunning == false else { return }
        guard Date() >= nextWatchdogAttempt else { return }
        watchdogFailures += 1
        // Jeda makin panjang bila terus gagal: 10, 20, 40 ... maks 300 detik.
        let wait = min(300, 10 * pow(2, Double(min(watchdogFailures - 1, 5))))
        nextWatchdogAttempt = Date().addingTimeInterval(wait)
        LarasLog.shared.warn("watchdog", "Layanan audio tidak berjalan; mencoba pulih (percobaan \(watchdogFailures))")
        Task { await self.startListening() }
    }

    // MARK: Pengaturan

    private func applySettings(old: AppSettings) {
        chatgpt.config = settings.chatgpt
        speech.languageCode = settings.ttsLanguage
        speech.voiceIdentifier = settings.ttsVoiceID
        speech.rate = Float(settings.ttsRate)
        speech.volume = Float(settings.ttsVolume)
        if old.alwaysOn != settings.alwaysOn { power.setPreventSleep(settings.alwaysOn) }
        if old.hotkeyActivate != settings.hotkeyActivate || old.hotkeyStandby != settings.hotkeyStandby || old.hotkeyPushToTalk != settings.hotkeyPushToTalk {
            registerHotKeys()
        }
        // Perubahan wake word berlaku langsung.
        detector.config = WakeWordDetector.Config(localeID: activeLocale.isEmpty ? settings.recognitionLocale : activeLocale, matcher: settings.matcher,
                                                  cooldownSeconds: settings.cooldownSeconds, commandGraceMs: settings.commandGraceMs)
        if old.inputDeviceUID != settings.inputDeviceUID { unstableDeviceUID = ""; configChangeTimes = [] }
        let needsRestart = old.inputDeviceUID != settings.inputDeviceUID || old.voiceProcessing != settings.voiceProcessing
            || old.customLanguageModel != settings.customLanguageModel || old.customWakeWord != settings.customWakeWord
            || old.recognitionLocale != settings.recognitionLocale || old.autoLocaleFallback != settings.autoLocaleFallback
        if needsRestart && wantListening && (isCapturing || state.isError) {
            scheduleRestart(after: 0.3, reason: "pengaturan mikrofon berubah")
        }
    }

    public var hotKeyHandler: ((UInt32) -> Void)?

    private func registerHotKeys() {
        if let k = KeyShortcut.parse(settings.hotkeyActivate) {
            HotKeyCenter.shared.register(id: 1, shortcut: k) { [weak self] in
                guard let self else { return }
                Task { await self.execute(.chatGPTVoice) }
            }
        } else { HotKeyCenter.shared.unregister(id: 1) }
        if let k = KeyShortcut.parse(settings.hotkeyStandby) {
            HotKeyCenter.shared.register(id: 2, shortcut: k) { [weak self] in self?.returnToStandby() }
        } else { HotKeyCenter.shared.unregister(id: 2) }
        if let k = KeyShortcut.parse(settings.hotkeyPushToTalk) {
            HotKeyCenter.shared.register(id: 3, shortcut: k) { [weak self] in self?.hotKeyHandler?(3) }
        } else { HotKeyCenter.shared.unregister(id: 3) }
    }

    // MARK: Pembantu

    public func setState(_ new: LarasState) {
        guard new != state else { return }
        if !LarasStateMachine.canTransition(from: state, to: new) {
            LarasLog.shared.warn("state", "Perpindahan tak biasa: \(state.title) → \(new.title)")
        }
        state = new
    }

    private func fail(_ reason: String, steps: [String]) {
        lastError = reason
        lastFailureSteps = steps
        setState(.error(reason))
        addActivity(reason, symbol: "exclamationmark.triangle")
        LarasLog.shared.error("engine", reason)
    }

    public func addActivity(_ text: String, symbol: String = "circle") {
        activity.insert(ActivityItem(date: Date(), text: text, symbol: symbol), at: 0)
        if activity.count > 100 { activity.removeLast(activity.count - 100) }
    }

    public func clearTestResults() { testHits = []; testSessions = 0; testTranscript = "" }

    public func refreshDevices() { inputDevices = AudioDevices.inputs() }

    public func refreshChatGPTInfo() {
        chatgpt.config = settings.chatgpt
        chatgptInfo = chatgpt.installation()
    }

    private func updateStats() {
        cpuPercent = stats.cpuPercent()
        memoryMB = ProcessStats.memoryMB()
    }

    public func diagnosticsReport() -> String {
        var r: [String] = []
        let info = Bundle.main.infoDictionary
        r.append("Hey Laras \(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["CFBundleVersion"] as? String ?? "-"))")
        r.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        r.append("Status: \(state.title)")
        r.append("Izin mikrofon: \(Permissions.microphone.rawValue), pengenalan ucapan: \(Permissions.speech.rawValue), aksesibilitas: \(Permissions.accessibility.rawValue)")
        let st = WakeWordDetector.status(localeID: settings.recognitionLocale)
        r.append("Pengenal ucapan \(st.localeID): tersedia=\(st.available), lokal=\(st.onDevice); dipakai: \(activeLocale.isEmpty ? "-" : activeLocale)")
        r.append("Bahasa lokal tersedia: \(WakeWordDetector.onDeviceLocales().joined(separator: ", "))")
        r.append("Model bahasa khusus wake word: \(languageModelActive ? "aktif" : "tidak aktif")")
        r.append("Dikte macOS: \(WakeWordDetector.dictationEnabled.map { $0 ? "aktif" : "mati" } ?? "tidak terbaca")")
        r.append("Mikrofon aktif: \(isCapturing ? micName : "tidak")")
        r.append("Perangkat input: " + inputDevices.map { "\($0.name) [\($0.transport)]" }.joined(separator: "; "))
        r.append("ChatGPT Desktop: \(chatgptInfo.installed ? "\(chatgptInfo.flavor.label) \(chatgptInfo.bundleID) \(chatgptInfo.version) di \(chatgptInfo.path)" : "tidak ditemukan; diperiksa: \(chatgptInfo.searched.joined(separator: ", "))") berjalan=\(chatgptInfo.running)")
        r.append("Wake word: \(detector.debugSummary)")
        if chatgptInfo.found.count > 1 { r.append("Aplikasi ChatGPT lain: \(chatgptInfo.found.dropFirst().joined(separator: "; "))") }
        r.append("Skema URL ChatGPT: \(chatgptInfo.urlSchemes.isEmpty ? "(tidak ada)" : chatgptInfo.urlSchemes.joined(separator: ", "))")
        r.append("Always On: \(power.isPreventingSleep), buka saat login: \(LoginItem.statusText)")
        r.append(String(format: "CPU: %.1f%%, RAM: %.0f MB", cpuPercent, memoryMB))
        if let l = lastLatency { r.append(String(format: "Waktu wake word → Voice: %.1f detik", l)) }
        if let e = lastError { r.append("Error terakhir: \(e)") }
        r.append("\n== Log ==\n" + LarasLog.shared.exportText())
        return r.joined(separator: "\n")
    }
}
