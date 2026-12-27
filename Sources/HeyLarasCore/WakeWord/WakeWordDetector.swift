import Foundation
import AVFoundation
import Speech

/// Deteksi wake word lokal:
/// 1. VAD energi berjalan terus (murah).
/// 2. Saat ada suara, audio (termasuk ~0,8 detik sebelumnya dari penyangga memori)
///    dikirim ke pengenal ucapan Apple dengan `requiresOnDeviceRecognition = true`,
///    jadi audio tidak dikirim ke cloud.
/// 3. Teks dicocokkan dengan `WakeWordMatcher`.
public final class WakeWordDetector {
    public struct Config {
        public var localeID: String
        public var matcher: WakeWordMatcher
        public var cooldownSeconds: Double
        public var commandGraceMs: Double
        public var maxSessionSeconds: Double
        public init(localeID: String = "id-ID", matcher: WakeWordMatcher = WakeWordMatcher(),
                    cooldownSeconds: Double = 4, commandGraceMs: Double = 800, maxSessionSeconds: Double = 7) {
            self.localeID = localeID; self.matcher = matcher; self.cooldownSeconds = cooldownSeconds
            self.commandGraceMs = commandGraceMs; self.maxSessionSeconds = maxSessionSeconds
        }
    }

    public struct RecognizerStatus: Sendable {
        public let localeID: String
        public let available: Bool
        public let onDevice: Bool
        public let message: String
    }

    public var config: Config {
        didSet { queue.async { self.vad.sensitivity = self.config.matcher.sensitivity } }
    }

    /// Main thread.
    public var onWake: ((WakeMatch) -> Void)?
    /// Main thread. Teks sementara/akhir, hanya untuk layar uji (tidak disimpan).
    public var onTranscript: ((String, Bool) -> Void)?
    /// Main thread, ~10x per detik: level dBFS dan ambang VAD.
    public var onLevel: ((Float, Float) -> Void)?
    /// Main thread: true saat pengenal ucapan sedang berjalan.
    public var onSessionChange: ((Bool) -> Void)?
    /// Main thread: error pengenal ucapan yang perlu ditampilkan.
    public var onError: ((String) -> Void)?

    private let queue = DispatchQueue(label: "id.uwais.heylaras.wake", qos: .userInitiated)
    private let opQueue: OperationQueue
    private let vad: VoiceActivityDetector
    private var ring = TimedRingBuffer<AVAudioPCMBuffer>(capacityMs: 800)
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var sessionStart: Date?
    private var sessionID = 0
    private var firedThisSession = false
    private var pending: WakeMatch?
    private var fireWork: DispatchWorkItem?
    private var endWork: DispatchWorkItem?
    private var lastFire = Date.distantPast
    private var lastSessionEnd = Date.distantPast
    private var lastHeardWords = 0
    private var lastSessionLog = Date.distantPast
    /// Jumlah sesi yang selesai tanpa wake word (untuk Diagnostik; teksnya tidak disimpan).
    public private(set) var sessionsWithoutWake = 0
    private var lastLevelReport = Date.distantPast
    private var paused = false
    public private(set) var sessionsStarted = 0
    /// Model bahasa khusus (opsional) untuk meningkatkan pengenalan "Laras".
    public var languageModel: SFSpeechLanguageModel.Configuration?

    public init(config: Config = Config()) {
        self.config = config
        self.vad = VoiceActivityDetector(sensitivity: config.matcher.sensitivity)
        let op = OperationQueue()
        op.maxConcurrentOperationCount = 1
        op.underlyingQueue = queue
        self.opQueue = op
    }

    public static let dictationDisabledMessage = "Dikte macOS sedang mati, jadi pengenal ucapan tidak bisa dipakai untuk wake word."

    /// Status Dikte macOS (pengenal ucapan Apple menolak bekerja bila Siri dan Dikte mati).
    /// nil = tidak bisa dibaca.
    public static var dictationEnabled: Bool? {
        let v = CFPreferencesCopyAppValue("Dictation Enabled" as CFString, "com.apple.assistant.support" as CFString)
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        return nil
    }

    public static func status(localeID: String) -> RecognizerStatus {
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: localeID)) else {
            return RecognizerStatus(localeID: localeID, available: false, onDevice: false, message: "Bahasa \(localeID) tidak didukung pengenal ucapan Apple.")
        }
        if !r.supportsOnDeviceRecognition {
            return RecognizerStatus(localeID: localeID, available: r.isAvailable, onDevice: false,
                                    message: "Bahasa \(localeID) belum bisa dikenali secara lokal di Mac ini. Pilih bahasa lain (mis. en-US) atau unduh bahasa dikte di Pengaturan Sistem > Keyboard > Dikte.")
        }
        return RecognizerStatus(localeID: localeID, available: r.isAvailable, onDevice: true, message: "Pengenalan lokal \(localeID) siap.")
    }

    /// Daftar bahasa yang bisa dikenali secara lokal di Mac ini.
    public static func onDeviceLocales() -> [String] {
        SFSpeechRecognizer.supportedLocales()
            .filter { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }
            .map { $0.identifier.replacingOccurrences(of: "_", with: "-") }
            .sorted()
    }

    /// Menyiapkan pengenal ucapan. Gagal bila bahasa tidak bisa diproses lokal:
    /// Hey Laras tidak pernah memakai pengenalan di server untuk wake word.
    public func prepare() throws {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw NSError(domain: "HeyLaras.Wake", code: 10, userInfo: [NSLocalizedDescriptionKey: "Izin Pengenalan Ucapan belum diberikan."])
        }
        let st = WakeWordDetector.status(localeID: config.localeID)
        guard st.onDevice, let r = SFSpeechRecognizer(locale: Locale(identifier: config.localeID)) else {
            throw NSError(domain: "HeyLaras.Wake", code: 11, userInfo: [NSLocalizedDescriptionKey: st.message])
        }
        r.queue = opQueue
        r.defaultTaskHint = .search
        recognizer = r
        queue.sync {
            vad.sensitivity = config.matcher.sensitivity
            vad.reset()
            paused = false
        }
    }

    public func setNoiseFloor(_ db: Float) { queue.async { self.vad.setNoiseFloor(db) } }

    public var currentNoiseFloor: Float { queue.sync { vad.noiseFloorDB } }

    /// Dipanggil dari thread audio.
    public func process(_ buffer: AVAudioPCMBuffer) {
        guard let copy = AudioCapture.copy(buffer) else { return }
        queue.async { self.handle(copy) }
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        guard !paused else { return }
        let ms = Double(buffer.frameLength) / buffer.format.sampleRate * 1000
        let level = AudioCapture.levelDB(buffer)
        let event = vad.process(levelDB: level, durationMs: ms)

        let now = Date()
        if now.timeIntervalSince(lastLevelReport) > 0.1 {
            lastLevelReport = now
            let th = vad.thresholdDB
            DispatchQueue.main.async { self.onLevel?(level, th) }
        }

        if let req = request {
            req.append(buffer)
            if let s = sessionStart, now.timeIntervalSince(s) > config.maxSessionSeconds {
                finishAudio()
            }
        } else {
            ring.append(buffer, ms: ms)
        }

        switch event {
        case .speechStarted:
            endWork?.cancel(); endWork = nil
            if request == nil, now.timeIntervalSince(lastFire) >= config.cooldownSeconds {
                startSession()
            }
        case .speechEnded:
            if request != nil {
                let work = DispatchWorkItem { [weak self] in self?.finishAudio() }
                endWork = work
                queue.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        case .none:
            // Suara masih berlangsung setelah sesi sebelumnya ditutup (mis. ruangan bising
            // atau bicara panjang): buka sesi baru agar "Hey Laras" tetap terdengar.
            if request == nil, vad.isSpeaking, now.timeIntervalSince(lastSessionEnd) > 0.5,
               now.timeIntervalSince(lastFire) >= config.cooldownSeconds {
                startSession()
            }
        }
    }

    /// Ringkasan keadaan deteksi untuk Diagnostik.
    public var debugSummary: String {
        queue.sync {
            "sesi pengenalan: \(sessionsStarted) (tanpa wake word \(sessionsWithoutWake)), bahasa \(config.localeID), lantai kebisingan \(String(format: "%.0f", vad.noiseFloorDB)) dBFS, ambang \(String(format: "%.0f", vad.thresholdDB)) dBFS, bicara: \(vad.isSpeaking ? "ya" : "tidak"), sesi aktif: \(request != nil ? "ya" : "tidak")" + (lastSessionProblem.isEmpty ? "" : ", masalah: \(lastSessionProblem)")
        }
    }

    public private(set) var lastSessionProblem = ""

    private func startSession() {
        guard let recognizer else { lastSessionProblem = "recognizer nil"; return }
        if !recognizer.isAvailable { lastSessionProblem = "recognizer tidak tersedia (isAvailable=false)" }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.taskHint = .search
        if let lm = languageModel { req.customizedLanguageModel = lm }
        var ctx = ["Hey Laras", "Halo Laras", "Hai Laras", "Laras"]
        if !config.matcher.customPhrase.isEmpty { ctx.append(config.matcher.customPhrase) }
        req.contextualStrings = ctx
        if #available(macOS 13, *) { req.addsPunctuation = false }
        for b in ring.drain() { req.append(b) }
        request = req
        sessionStart = Date()
        sessionID += 1
        sessionsStarted += 1
        firedThisSession = false
        pending = nil
        let sid = sessionID
        DispatchQueue.main.async { self.onSessionChange?(true) }
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            // Handler berjalan di `queue` (lewat opQueue).
            guard let self, sid == self.sessionID else { return }
            if let result {
                let text = result.bestTranscription.formattedString
                let isFinal = result.isFinal
                self.lastHeardWords = text.split(separator: " ").count
                DispatchQueue.main.async { self.onTranscript?(text, isFinal) }
                self.evaluate(text: text, isFinal: isFinal)
                if isFinal { self.endSession() }
            }
            if let error {
                let ns = error as NSError
                // 1110 = tidak ada ucapan, 216/301 = dibatalkan: normal.
                if ![1110, 216, 301, 203].contains(ns.code) {
                    LarasLog.shared.warn("wake", "Pengenal ucapan: \(ns.domain) \(ns.code) \(ns.localizedDescription)")
                    if ns.code == 201 {
                        DispatchQueue.main.async { self.onError?(WakeWordDetector.dictationDisabledMessage) }
                    } else if ns.code == 1101 || ns.code == 1700 {
                        DispatchQueue.main.async { self.onError?("Pengenal ucapan lokal bermasalah: \(ns.localizedDescription)") }
                    }
                }
                self.firePendingIfAny()
                self.endSession()
            }
        }
    }

    private func evaluate(text: String, isFinal: Bool) {
        guard !firedThisSession else { return }
        guard let m = config.matcher.match(text) else { return }
        pending = m
        fireWork?.cancel()
        if isFinal {
            fire(m)
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let p = self.pending else { return }
            self.fire(p)
        }
        fireWork = work
        queue.asyncAfter(deadline: .now() + config.commandGraceMs / 1000, execute: work)
    }

    private func firePendingIfAny() {
        if !firedThisSession, let p = pending { fire(p) }
    }

    private func fire(_ m: WakeMatch) {
        guard !firedThisSession else { return }
        let now = Date()
        guard now.timeIntervalSince(lastFire) >= config.cooldownSeconds else { return }
        firedThisSession = true
        lastFire = now
        fireWork?.cancel(); fireWork = nil
        LarasLog.shared.info("wake", "Wake word terdeteksi: \(m.phrase) (skor \(String(format: "%.2f", m.score)))")
        DispatchQueue.main.async { self.onWake?(m) }
        task?.cancel()
        endSession()
    }

    private func finishAudio() {
        endWork?.cancel(); endWork = nil
        guard let req = request else { return }
        req.endAudio()
        // Bila hasil akhir tidak datang, tutup sesi setelah 2 detik.
        let sid = sessionID
        queue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, self.sessionID == sid, self.request != nil else { return }
            self.firePendingIfAny()
            self.task?.cancel()
            self.endSession()
        }
    }

    private func endSession() {
        guard request != nil || task != nil else { return }
        if !firedThisSession {
            sessionsWithoutWake += 1
            // Hanya jumlah kata yang dicatat, bukan isi ucapan. Paling sering sekali per 15 detik.
            if Date().timeIntervalSince(lastSessionLog) > 15 {
                lastSessionLog = Date()
                LarasLog.shared.info("wake", "Sesi pengenalan #\(sessionsStarted) selesai tanpa wake word (\(lastHeardWords) kata terdengar). Teksnya bisa dilihat di Wake Word > mode uji.")
            }
        }
        lastHeardWords = 0
        request = nil
        task = nil
        sessionStart = nil
        lastSessionEnd = Date()
        sessionID += 1
        ring.clear()
        DispatchQueue.main.async { self.onSessionChange?(false) }
    }

    /// Menghentikan pemrosesan (mis. saat ChatGPT Voice aktif) dan membuang audio sementara.
    public func pause() {
        queue.async {
            self.paused = true
            self.fireWork?.cancel(); self.endWork?.cancel()
            self.task?.cancel()
            self.endSession()
            self.ring.clear()
            self.vad.reset()
        }
    }

    public func resume() {
        queue.async {
            self.paused = false
            self.vad.reset()
        }
    }

    /// Mengatur ulang jeda antaraktivasi (dipakai setelah percakapan selesai).
    public func markActivated() { queue.async { self.lastFire = Date() } }

    // MARK: - Uji dengan berkas audio

    /// Memasukkan berkas audio ke jalur deteksi yang sama dengan mikrofon (untuk uji otomatis).
    public func feed(fileURL: URL, realtimeFactor: Double = 4) throws {
        let file = try AVAudioFile(forReading: fileURL)
        let fmt = file.processingFormat
        guard let conv = AVAudioConverter(from: fmt, to: AudioCapture.targetFormat) else {
            throw NSError(domain: "HeyLaras.Wake", code: 20, userInfo: [NSLocalizedDescriptionKey: "Format berkas tidak didukung"])
        }
        let chunk = AVAudioFrameCount(fmt.sampleRate / 10)
        func push(_ b: AVAudioPCMBuffer) {
            process(b)
            Thread.sleep(forTimeInterval: Double(b.frameLength) / b.format.sampleRate / realtimeFactor)
        }
        // sunyi di awal agar lantai kebisingan terbentuk
        for _ in 0..<6 { push(WakeWordDetector.silence(frames: 1600)) }
        while file.framePosition < file.length {
            guard let inBuf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: chunk) else { break }
            let remaining = AVAudioFrameCount(file.length - file.framePosition)
            try file.read(into: inBuf, frameCount: min(chunk, remaining))
            if inBuf.frameLength == 0 { break }
            guard let out = AVAudioPCMBuffer(pcmFormat: AudioCapture.targetFormat, frameCapacity: 2000) else { break }
            var given = false
            var err: NSError?
            _ = conv.convert(to: out, error: &err) { _, st in
                if given { st.pointee = .noDataNow; return nil }
                given = true; st.pointee = .haveData; return inBuf
            }
            if out.frameLength > 0 { push(out) }
        }
        for _ in 0..<14 { push(WakeWordDetector.silence(frames: 1600)) }
    }

    public static func silence(frames: AVAudioFrameCount) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: AudioCapture.targetFormat, frameCapacity: frames)!
        b.frameLength = frames
        if let d = b.floatChannelData {
            for i in 0..<Int(frames) { d[0][i] = Float.random(in: -0.0005...0.0005) }
        }
        return b
    }
}
