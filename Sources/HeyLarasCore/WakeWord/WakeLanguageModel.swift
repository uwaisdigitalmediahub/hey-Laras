import Foundation
import Speech

/// Model bahasa khusus (macOS 14+) agar pengenal ucapan lokal lebih mudah mengenali "Laras".
/// Dibuat sekali di Mac ini dari daftar frasa wake word; tidak ada data yang dikirim keluar.
public enum WakeLanguageModel {
    private static var cache: [String: SFSpeechLanguageModel.Configuration] = [:]
    /// Bahasa yang sudah gagal dibuatkan model selama aplikasi berjalan: tidak dicoba ulang.
    private static var failed: Set<String> = []

    public static func hasFailed(localeID: String, customPhrase: String) -> Bool {
        let custom = customPhrase.trimmingCharacters(in: .whitespaces).isEmpty ? "Hey Laras" : customPhrase
        return failed.contains("\(localeID)|\(custom)|v1")
    }

    static func folder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Hey Laras/LanguageModel", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Menyiapkan model. nil bila gagal (Laras tetap jalan tanpa model khusus).
    public static func prepare(localeID: String, customPhrase: String) async -> SFSpeechLanguageModel.Configuration? {
        let custom = customPhrase.trimmingCharacters(in: .whitespaces).isEmpty ? "Hey Laras" : customPhrase
        let key = "\(localeID)|\(custom)|v1"
        if let c = cache[key] { return c }
        if failed.contains(key) { return nil }
        let safe = String(key.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" })
        let dir = folder()
        let asset = dir.appendingPathComponent("\(safe).bin")
        let lm = dir.appendingPathComponent("\(safe).lm")
        let vocab = dir.appendingPathComponent("\(safe).vocab")
        let locale = Locale(identifier: localeID.replacingOccurrences(of: "-", with: "_"))
        let config = SFSpeechLanguageModel.Configuration(languageModel: lm, vocabulary: vocab)

        func build(withPronunciation: Bool) -> SFCustomLanguageModelData {
            if withPronunciation {
                return SFCustomLanguageModelData(locale: locale, identifier: "id.uwais.heylaras.wake", version: "1.0") {
                    SFCustomLanguageModelData.PhraseCount(phrase: "Hey Laras", count: 300)
                    SFCustomLanguageModelData.PhraseCount(phrase: "Halo Laras", count: 300)
                    SFCustomLanguageModelData.PhraseCount(phrase: "Hai Laras", count: 300)
                    SFCustomLanguageModelData.PhraseCount(phrase: "Laras", count: 150)
                    SFCustomLanguageModelData.PhraseCount(phrase: custom, count: 300)
                    SFCustomLanguageModelData.PhraseCount(phrase: "Hey Laras buka Skydive", count: 40)
                    SFCustomLanguageModelData.PhraseCount(phrase: "Hey Laras gunakan Gemini", count: 40)
                    SFCustomLanguageModelData.PhraseCount(phrase: "Laras kembali ke ChatGPT", count: 40)
                    SFCustomLanguageModelData.CustomPronunciation(grapheme: "Laras", phonemes: ["l A r @ s", "l A r A s"])
                }
            }
            return SFCustomLanguageModelData(locale: locale, identifier: "id.uwais.heylaras.wake", version: "1.0") {
                SFCustomLanguageModelData.PhraseCount(phrase: "Hey Laras", count: 300)
                SFCustomLanguageModelData.PhraseCount(phrase: "Halo Laras", count: 300)
                SFCustomLanguageModelData.PhraseCount(phrase: "Hai Laras", count: 300)
                SFCustomLanguageModelData.PhraseCount(phrase: "Laras", count: 150)
                SFCustomLanguageModelData.PhraseCount(phrase: custom, count: 300)
                SFCustomLanguageModelData.PhraseCount(phrase: "Hey Laras buka Skydive", count: 40)
                SFCustomLanguageModelData.PhraseCount(phrase: "Hey Laras gunakan Gemini", count: 40)
                SFCustomLanguageModelData.PhraseCount(phrase: "Laras kembali ke ChatGPT", count: 40)
            }
        }

        for withPron in [true, false] {
            do {
                try? FileManager.default.removeItem(at: asset)
                try await build(withPronunciation: withPron).export(to: asset)
                try await SFSpeechLanguageModel.prepareCustomLanguageModel(for: asset, clientIdentifier: "id.uwais.heylaras", configuration: config)
                cache[key] = config
                LarasLog.shared.info("wake", "Model bahasa khusus siap (\(localeID)\(withPron ? ", dengan lafal Laras" : ""))")
                return config
            } catch {
                LarasLog.shared.warn("wake", "Model bahasa khusus gagal (\(localeID), lafal=\(withPron)): \(error.localizedDescription)")
            }
        }
        failed.insert(key)
        return nil
    }
}
