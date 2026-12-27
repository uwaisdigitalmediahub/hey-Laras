import Foundation

public enum VADEvent: Equatable, Sendable { case speechStarted, speechEnded }

/// Deteksi aktivitas suara berbasis energi dengan lantai kebisingan adaptif.
/// Dipakai sebagai gerbang: pengenal ucapan hanya berjalan saat ada suara,
/// sehingga CPU saat standby tetap rendah.
public final class VoiceActivityDetector {
    public private(set) var noiseFloorDB: Float
    public private(set) var isSpeaking = false
    public var sensitivity: Double { didSet { sensitivity = min(max(sensitivity, 0), 1) } }
    public var minSpeechMs: Double = 120
    public var hangoverMs: Double = 700

    private var aboveMs: Double = 0
    private var belowMs: Double = 0

    public init(sensitivity: Double = 0.5, initialNoiseFloorDB: Float = -60) {
        self.sensitivity = min(max(sensitivity, 0), 1)
        self.noiseFloorDB = initialNoiseFloorDB
    }

    /// Ambang suara saat ini, dalam dBFS.
    public var thresholdDB: Float {
        let margin = Float(18 - 12 * sensitivity) // sens 1 -> 6 dB, sens 0 -> 18 dB
        return max(noiseFloorDB + margin, -58)
    }

    public func setNoiseFloor(_ db: Float) { noiseFloorDB = min(max(db, -90), -20) }

    public func reset() {
        isSpeaking = false; aboveMs = 0; belowMs = 0
    }

    /// Memproses satu potong audio. `levelDB` adalah RMS dalam dBFS.
    public func process(levelDB: Float, durationMs: Double) -> VADEvent? {
        let level = levelDB.isFinite ? levelDB : -120
        if !isSpeaking {
            // Lantai kebisingan menyesuaikan pelan saat sunyi, cepat saat turun.
            if level < noiseFloorDB {
                noiseFloorDB = max(-90, noiseFloorDB * 0.7 + level * 0.3)
            } else if level < thresholdDB {
                noiseFloorDB = min(-20, noiseFloorDB * 0.98 + level * 0.02)
            }
        }
        if level >= thresholdDB {
            aboveMs += durationMs
            belowMs = 0
            if !isSpeaking && aboveMs >= minSpeechMs {
                isSpeaking = true
                return .speechStarted
            }
        } else {
            belowMs += durationMs
            if !isSpeaking { aboveMs = max(0, aboveMs - durationMs) }
            if isSpeaking && belowMs >= hangoverMs {
                isSpeaking = false
                aboveMs = 0
                return .speechEnded
            }
        }
        return nil
    }

    /// RMS dBFS dari sampel float.
    public static func rmsDB(_ samples: UnsafePointer<Float>, count: Int) -> Float {
        guard count > 0 else { return -120 }
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let rms = sqrt(sum / Float(count))
        return rms > 0 ? 20 * log10(rms) : -120
    }

    public static func rmsDB(_ samples: [Float]) -> Float {
        samples.withUnsafeBufferPointer { rmsDB($0.baseAddress!, count: $0.count) }
    }
}

/// Penyangga cincin berbatas durasi, untuk menyimpan audio sesaat sebelum suara terdeteksi.
/// Isinya hanya di memori dan selalu ditimpa; tidak pernah ditulis ke disk.
public struct TimedRingBuffer<T> {
    public private(set) var items: [(item: T, ms: Double)] = []
    public let capacityMs: Double
    public private(set) var totalMs: Double = 0

    public init(capacityMs: Double) { self.capacityMs = capacityMs }

    public mutating func append(_ item: T, ms: Double) {
        items.append((item, ms))
        totalMs += ms
        while totalMs > capacityMs, items.count > 1 {
            totalMs -= items.removeFirst().ms
        }
    }

    public mutating func drain() -> [T] {
        let out = items.map { $0.item }
        items.removeAll(); totalMs = 0
        return out
    }

    public mutating func clear() { items.removeAll(); totalMs = 0 }
}
