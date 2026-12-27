import Foundation

/// Semua pengaturan Hey Laras. Disimpan sebagai JSON di UserDefaults.
/// API key TIDAK disimpan di sini, melainkan di Keychain.
public struct AppSettings: Codable, Equatable, Sendable {
    // Wake word
    public var wakePhrases: [WakePhrase] = [.heyLaras, .haloLaras, .haiLaras]
    public var customWakeWord: String = ""
    public var wakeAliases: [String] = []
    public var sensitivity: Double = 0.5
    public var recognitionLocale: String = "id-ID"
    /// Bila bahasa pilihan tidak tersedia lokal, pakai bahasa lokal lain (tetap tanpa server).
    public var autoLocaleFallback: Bool = true
    /// Model bahasa khusus agar "Laras" lebih mudah dikenali (dibuat lokal, macOS 14+).
    public var customLanguageModel: Bool = true
    public var cooldownSeconds: Double = 4
    public var commandGraceMs: Double = 800
    public var calibratedNoiseFloorDB: Double = 0 // 0 = belum dikalibrasi

    // Mikrofon
    public var inputDeviceUID: String = ""
    public var voiceProcessing: Bool = false

    // Always On
    public var listenOnLaunch: Bool = true
    public var alwaysOn: Bool = false
    public var autoStandbyMinutes: Double = 30
    public var resumeDelaySeconds: Double = 1.5
    public var lockedRequestMinutes: Double = 3

    // Umpan balik
    public var activationSound: Bool = true
    public var spokenFeedback: Bool = true

    // ChatGPT
    public var chatgpt = ChatGPTConfig()

    // Skydive
    public var skydiveEnabled: Bool = false
    public var skydiveShortcut: String = "ctrl+space"
    public var skydiveSidebar = AXLabelMatcher(include: ["skydive"], exclude: [])

    // Pintasan global
    public var hotkeyActivate: String = "opt+cmd+l"
    public var hotkeyStandby: String = "opt+cmd+."
    public var hotkeyPushToTalk: String = "opt+cmd+k"

    // AI
    public var activeProvider: ProviderKind = .chatgpt
    public var providers = ProviderSettings()
    public var openClawSession: String = ""

    // Mode AI internal
    public var sttLocale: String = "id-ID"
    public var allowServerSpeech: Bool = false
    public var endOfSpeechMs: Double = 1100
    public var conversationSilenceTurns: Int = 2
    public var bargeIn: Bool = false
    public var historyEnabled: Bool = true
    public var memoryEnabled: Bool = true

    // Otomatisasi Mac
    public var automation = AutomationPermissions()

    // Suara Laras (TTS)
    public var ttsVoiceID: String = ""
    public var ttsLanguage: String = "id-ID"
    public var ttsRate: Double = 0.5
    public var ttsVolume: Double = 1.0

    public var onboardingDone: Bool = false

    public init() {}

    public var matcher: WakeWordMatcher {
        WakeWordMatcher(enabled: Set(wakePhrases), customPhrase: customWakeWord, aliases: wakeAliases, sensitivity: sensitivity)
    }
}

/// Memuat dan menyimpan pengaturan. Kunci baru otomatis memakai nilai bawaan.
public enum SettingsStore {
    public static var key = "heylaras.settings.v1"

    public static func load(defaults: UserDefaults = .standard) -> AppSettings {
        guard let data = defaults.data(forKey: key) else { return AppSettings() }
        return decodeMerged(data) ?? AppSettings()
    }

    public static func save(_ s: AppSettings, defaults: UserDefaults = .standard) {
        if let d = try? JSONEncoder().encode(s) { defaults.set(d, forKey: key) }
    }

    /// Menggabungkan JSON tersimpan di atas nilai bawaan, agar pengaturan lama tetap terbaca
    /// setelah versi baru menambah kolom.
    public static func decodeMerged<T: Codable>(_ data: Data, defaultValue: T) -> T? {
        guard let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(defaultValue)),
              let stored = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let merged = deepMerge(base, stored)
        guard let md = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return try? JSONDecoder().decode(T.self, from: md)
    }

    static func decodeMerged(_ data: Data) -> AppSettings? { decodeMerged(data, defaultValue: AppSettings()) }

    static func deepMerge(_ base: Any, _ over: Any) -> Any {
        guard var b = base as? [String: Any], let o = over as? [String: Any] else { return over }
        for (k, v) in o {
            if let bv = b[k] { b[k] = deepMerge(bv, v) } else { b[k] = v }
        }
        return b
    }
}
