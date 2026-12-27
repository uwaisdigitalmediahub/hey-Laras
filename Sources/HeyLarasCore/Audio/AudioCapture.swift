import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio

/// Mengambil audio mikrofon dengan AVAudioEngine dan mengubahnya menjadi
/// mono 16 kHz Float32. Audio hanya diteruskan ke callback, tidak disimpan.
public final class AudioCapture {
    public static let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    public private(set) var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    public private(set) var isRunning = false
    public private(set) var activeDeviceName = ""
    private var configObserver: NSObjectProtocol?

    /// Dipanggil di thread audio dengan buffer mono 16 kHz.
    public var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    /// Dipanggil di main thread saat konfigurasi audio berubah (mis. mikrofon dicabut).
    public var onConfigurationChange: (() -> Void)?

    public init() {}

    public func start(deviceUID: String?, voiceProcessing: Bool) throws {
        stop()
        let engine = AVAudioEngine()
        let input = engine.inputNode

        if voiceProcessing {
            do { try input.setVoiceProcessingEnabled(true) } catch {
                LarasLog.shared.warn("audio", "Peredam bising Apple tidak bisa diaktifkan: \(error.localizedDescription)")
            }
        }

        if let uid = deviceUID, !uid.isEmpty, let dev = AudioDevices.device(uid: uid), dev.isInput, let unit = input.audioUnit {
            var devID = dev.id
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &devID, UInt32(MemoryLayout<AudioDeviceID>.size))
            if status == noErr {
                activeDeviceName = dev.name
            } else {
                LarasLog.shared.warn("audio", "Gagal memilih mikrofon \(dev.name) (kode \(status)), memakai mikrofon default")
                activeDeviceName = AudioDevices.all().first { $0.id == AudioDevices.defaultInputID() }?.name ?? "Default"
            }
        } else {
            activeDeviceName = AudioDevices.all().first { $0.id == AudioDevices.defaultInputID() }?.name ?? "Default"
        }

        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else {
            throw NSError(domain: "HeyLaras.Audio", code: 1, userInfo: [NSLocalizedDescriptionKey: "Mikrofon tidak tersedia atau tidak memberi audio."])
        }
        guard let conv = AVAudioConverter(from: inFormat, to: AudioCapture.targetFormat) else {
            throw NSError(domain: "HeyLaras.Audio", code: 2, userInfo: [NSLocalizedDescriptionKey: "Format audio mikrofon tidak didukung."])
        }
        self.converter = conv

        let bufferSize = AVAudioFrameCount(max(1024, Int(inFormat.sampleRate / 10))) // ~100 ms
        input.installTap(onBus: 0, bufferSize: bufferSize, format: inFormat) { [weak self] buffer, _ in
            guard let self, let out = self.convert(buffer) else { return }
            self.onBuffer?(out)
        }

        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self, weak engine] _ in
            if let engine, engine.isRunning {
                // Mesin audio tetap berjalan: tidak perlu menyalakan ulang.
                return
            }
            LarasLog.shared.warn("audio", "Konfigurasi audio berubah (perangkat dicabut/diganti)")
            self?.onConfigurationChange?()
        }

        engine.prepare()
        try engine.start()
        self.engine = engine
        isRunning = true
        LarasLog.shared.info("audio", "Mikrofon aktif: \(activeDeviceName) @ \(Int(inFormat.sampleRate)) Hz, \(inFormat.channelCount) kanal")
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else { return nil }
        let ratio = AudioCapture.targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let out = AVAudioPCMBuffer(pcmFormat: AudioCapture.targetFormat, frameCapacity: capacity) else { return nil }
        var supplied = false
        var err: NSError?
        let status = converter.convert(to: out, error: &err) { _, outStatus in
            if supplied { outStatus.pointee = .noDataNow; return nil }
            supplied = true
            outStatus.pointee = .haveData
            return buffer
        }
        if status == .error || out.frameLength == 0 { return nil }
        return out
    }

    public func stop() {
        if let obs = configObserver { NotificationCenter.default.removeObserver(obs); configObserver = nil }
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        converter = nil
        if isRunning { LarasLog.shared.info("audio", "Mikrofon dilepas") }
        isRunning = false
    }

    /// Salinan buffer agar aman disimpan sementara di penyangga.
    public static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
        c.frameLength = b.frameLength
        if let src = b.floatChannelData, let dst = c.floatChannelData {
            for ch in 0..<Int(b.format.channelCount) {
                dst[ch].update(from: src[ch], count: Int(b.frameLength))
            }
        }
        return c
    }

    public static func levelDB(_ b: AVAudioPCMBuffer) -> Float {
        guard let d = b.floatChannelData else { return -120 }
        return VoiceActivityDetector.rmsDB(d[0], count: Int(b.frameLength))
    }
}
