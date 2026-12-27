import Foundation

/// Status utama Hey Laras. Dipakai oleh state machine, menu bar, dan dashboard.
public enum LarasState: Equatable, Sendable {
    case standby              // menunggu, hanya deteksi aktivitas suara (hemat CPU)
    case listening            // ada suara, pengenal ucapan lokal sedang mencocokkan wake word
    case wakeWordDetected     // "Hey Laras" terdengar
    case launching            // membuka ChatGPT / provider
    case connecting           // menekan tombol Voice dan memverifikasi
    case conversationActive   // percakapan suara sedang berjalan
    case conversationEnded    // percakapan selesai, segera kembali ke standby
    case thinking             // mode AI internal: menunggu jawaban
    case speaking             // mode AI internal: Laras berbicara
    case executing            // menjalankan perintah Mac / OpenClaw
    case muted                // mikrofon dimatikan pengguna
    case paused               // deteksi dihentikan (Stop All / belum dimulai)
    case error(String)

    public var title: String {
        switch self {
        case .standby: return "Standby"
        case .listening: return "Mendengarkan"
        case .wakeWordDetected: return "Wake word terdeteksi"
        case .launching: return "Membuka"
        case .connecting: return "Menghubungkan"
        case .conversationActive: return "Percakapan aktif"
        case .conversationEnded: return "Percakapan selesai"
        case .thinking: return "Berpikir"
        case .speaking: return "Berbicara"
        case .executing: return "Menjalankan"
        case .muted: return "Mikrofon dibisukan"
        case .paused: return "Berhenti"
        case .error: return "Error"
        }
    }

    /// Nama SF Symbol untuk ikon menu bar.
    public var symbol: String {
        switch self {
        case .standby: return "waveform.circle"
        case .listening: return "ear"
        case .wakeWordDetected: return "sparkles"
        case .launching, .connecting: return "arrow.triangle.2.circlepath.circle"
        case .conversationActive: return "waveform.circle.fill"
        case .conversationEnded: return "checkmark.circle"
        case .thinking: return "ellipsis.circle"
        case .speaking: return "speaker.wave.2.circle"
        case .executing: return "gearshape.circle"
        case .muted: return "mic.slash.circle"
        case .paused: return "pause.circle"
        case .error: return "exclamationmark.triangle"
        }
    }

    public var isError: Bool { if case .error = self { return true }; return false }

    /// Apakah wake word boleh aktif pada status ini.
    public var allowsWakeWord: Bool {
        switch self {
        case .standby, .listening: return true
        default: return false
        }
    }

    public var key: String {
        switch self {
        case .error: return "error"
        default: return title
        }
    }
}

/// Aturan perpindahan status. Status pemulihan (standby, paused, muted, error)
/// selalu boleh dituju agar aplikasi tidak pernah terkunci.
public enum LarasStateMachine {
    public static func canTransition(from: LarasState, to: LarasState) -> Bool {
        switch to {
        case .standby, .paused, .muted, .error: return true
        default: break
        }
        switch (from, to) {
        case (.standby, .listening), (.listening, .standby): return true
        case (.standby, .wakeWordDetected), (.listening, .wakeWordDetected): return true
        case (.wakeWordDetected, .launching), (.wakeWordDetected, .executing),
             (.wakeWordDetected, .thinking), (.wakeWordDetected, .listening): return true
        case (.standby, .launching), (.paused, .launching), (.muted, .launching),
             (.listening, .launching), (.error, .launching), (.conversationEnded, .launching): return true
        case (.launching, .connecting): return true
        case (.connecting, .conversationActive), (.launching, .conversationActive): return true
        case (.conversationActive, .conversationEnded): return true
        case (.conversationEnded, .listening): return true
        // mode AI internal
        case (.conversationActive, .listening), (.conversationActive, .thinking),
             (.conversationActive, .speaking), (.conversationActive, .executing): return true
        case (.listening, .thinking), (.thinking, .speaking), (.speaking, .listening),
             (.speaking, .conversationActive), (.thinking, .conversationActive),
             (.thinking, .executing), (.executing, .speaking), (.executing, .conversationActive),
             (.speaking, .conversationEnded), (.listening, .conversationEnded),
             (.thinking, .conversationEnded), (.executing, .conversationEnded): return true
        case (.standby, .executing), (.listening, .executing), (.paused, .executing): return true
        case (.standby, .thinking), (.paused, .thinking): return true
        default: return false
        }
    }
}
