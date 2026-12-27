import Foundation
import AVFoundation
import Speech

/// Mendengarkan satu ucapan untuk mode AI internal (speech-to-text).
/// Bawaan: hanya pengenalan lokal. Pengenalan di server Apple hanya dipakai bila pengguna mengizinkan.
public final class SpeechListener {
    public struct Options {
        public var localeID = "id-ID"
        public var allowServer = false
        public var deviceUID: String? = nil
        public var voiceProcessing = false
        public var endSilenceMs: Double = 1100
        public var noSpeechTimeout: Double = 8
        public var maxSeconds: Double = 40
        public var sensitivity: Double = 0.5
        public var noiseFloorDB: Float? = nil
        public init() {}
    }

    private let capture = AudioCapture()
    private let queue = DispatchQueue(label: "id.uwais.heylaras.stt")
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var bargeVAD: VoiceActivityDetector?

    public init() {}

    public enum ListenError: Error, LocalizedError {
        case unavailable(String)
        public var errorDescription: String? { if case .unavailable(let s) = self { return s }; return nil }
    }

    /// Mengembalikan teks, atau nil bila tidak ada ucapan sampai batas waktu.
    public func listenOnce(_ o: Options, onPartial: @escaping (String) -> Void = { _ in }, onLevel: @escaping (Float) -> Void = { _ in }) async throws -> String? {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw ListenError.unavailable("Izin Pengenalan Ucapan belum diberikan.") }
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: o.localeID)) else { throw ListenError.unavailable("Bahasa \(o.localeID) tidak didukung.") }
        if !rec.supportsOnDeviceRecognition && !o.allowServer {
            throw ListenError.unavailable("Bahasa \(o.localeID) tidak bisa dikenali lokal. Pilih bahasa lain atau izinkan pengenalan server Apple di halaman Suara.")
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = rec.supportsOnDeviceRecognition && !o.allowServer ? true : rec.supportsOnDeviceRecognition
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        let vad = VoiceActivityDetector(sensitivity: o.sensitivity, initialNoiseFloorDB: o.noiseFloorDB ?? -60)
        vad.hangoverMs = o.endSilenceMs

        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<String?, Error>) in
            var done = false
            var heardSpeech = false
            var latest = ""
            let start = Date()
            let finish: (Result<String?, Error>) -> Void = { r in
                self.queue.async {
                    guard !done else { return }
                    done = true
                    self.capture.stop()
                    self.task?.cancel()
                    self.task = nil
                    self.request = nil
                    c.resume(with: r)
                }
            }
            request = req
            task = rec.recognitionTask(with: req) { result, error in
                if let result {
                    latest = result.bestTranscription.formattedString
                    let l = latest
                    DispatchQueue.main.async { onPartial(l) }
                    if result.isFinal { finish(.success(latest.isEmpty ? nil : latest)) }
                }
                if let error {
                    let code = (error as NSError).code
                    if [1110, 216, 301].contains(code) || !latest.isEmpty { finish(.success(latest.isEmpty ? nil : latest)) }
                    else { finish(.failure(error)) }
                }
            }
            capture.onBuffer = { [weak self] buf in
                guard let self, let copy = AudioCapture.copy(buf) else { return }
                self.queue.async {
                    guard !done else { return }
                    req.append(copy)
                    let ms = Double(copy.frameLength) / copy.format.sampleRate * 1000
                    let level = AudioCapture.levelDB(copy)
                    DispatchQueue.main.async { onLevel(level) }
                    switch vad.process(levelDB: level, durationMs: ms) {
                    case .speechStarted: heardSpeech = true
                    case .speechEnded: req.endAudio()
                    case .none: break
                    }
                    let elapsed = Date().timeIntervalSince(start)
                    if !heardSpeech && elapsed > o.noSpeechTimeout { finish(.success(nil)) }
                    if elapsed > o.maxSeconds { req.endAudio() }
                }
            }
            do {
                try capture.start(deviceUID: o.deviceUID, voiceProcessing: o.voiceProcessing)
            } catch {
                finish(.failure(error))
            }
        }
    }

    public func cancel() {
        queue.async {
            self.request?.endAudio()
            self.task?.cancel()
        }
        capture.stop()
    }

    // MARK: Barge-in

    /// Memantau mikrofon saat Laras berbicara; memanggil `onSpeech` bila pengguna menyela.
    public func startBargeInMonitor(deviceUID: String?, voiceProcessing: Bool, noiseFloorDB: Float?, onSpeech: @escaping () -> Void) {
        let vad = VoiceActivityDetector(sensitivity: 0.3, initialNoiseFloorDB: noiseFloorDB ?? -55)
        vad.minSpeechMs = 300 // lebih ketat agar suara Laras sendiri tidak dianggap sela
        bargeVAD = vad
        var fired = false
        capture.onBuffer = { buf in
            let ms = Double(buf.frameLength) / buf.format.sampleRate * 1000
            if !fired, vad.process(levelDB: AudioCapture.levelDB(buf), durationMs: ms) == .speechStarted {
                fired = true
                DispatchQueue.main.async { onSpeech() }
            }
        }
        try? capture.start(deviceUID: deviceUID, voiceProcessing: voiceProcessing)
    }

    public func stopBargeInMonitor() {
        capture.stop()
        bargeVAD = nil
    }
}
