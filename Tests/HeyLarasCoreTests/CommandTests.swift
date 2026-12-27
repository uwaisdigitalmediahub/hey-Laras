import XCTest
@testable import HeyLarasCore

final class CommandParserTests: XCTestCase {
    let p = CommandParser()

    func testEmptyOpensChatGPT() {
        XCTAssertEqual(p.parse(""), .chatGPTVoice)
        XCTAssertEqual(p.parse("  "), .chatGPTVoice)
    }

    func testSkydive() {
        XCTAssertEqual(p.parse("buka Skydive"), .skydive)
        XCTAssertEqual(p.parse("bantu aku mengendalikan komputer"), .skydive)
    }

    func testStandby() {
        XCTAssertEqual(p.parse("kembali ke standby"), .standby)
        XCTAssertEqual(p.parse("berhenti"), .standby)
    }

    func testProviders() {
        XCTAssertEqual(p.parse("gunakan Gemini"), .switchProvider(.gemini))
        XCTAssertEqual(p.parse("pakai DeepSeek"), .switchProvider(.deepseek))
        XCTAssertEqual(p.parse("gunakan Ollama"), .switchProvider(.ollama))
        XCTAssertEqual(p.parse("kembali ke ChatGPT"), .switchProvider(.chatgpt))
    }

    func testOpenClaw() {
        XCTAssertEqual(p.parse("jalankan OpenClaw"), .openClaw(task: nil))
        if case .openClaw(let t) = p.parse("jalankan OpenClaw untuk merangkum email hari ini") {
            XCTAssertEqual(t?.lowercased(), "merangkum email hari ini")
        } else { XCTFail() }
    }

    func testApps() {
        XCTAssertEqual(p.parse("buka aplikasi Safari"), .openApp("Safari"))
        XCTAssertEqual(p.parse("tutup Spotify"), .quitApp("Spotify"))
        XCTAssertEqual(p.parse("tolong buka Notes dong"), .openApp("Notes"))
    }

    func testWebsite() {
        XCTAssertEqual(p.parse("buka youtube.com"), .openWebsite("https://youtube.com"))
        XCTAssertEqual(p.parse("buka website tokopedia"), .openWebsite("https://www.tokopedia.com"))
        XCTAssertEqual(p.parse("buka google titik com"), .openWebsite("https://google.com"))
    }

    func testVolume() {
        XCTAssertEqual(p.parse("atur volume ke 30"), .setVolume(30))
        XCTAssertEqual(p.parse("naikkan volume"), .changeVolume(15))
        XCTAssertEqual(p.parse("turunkan volume 10"), .changeVolume(-10))
        XCTAssertEqual(p.parse("bisukan suara"), .mute)
    }

    func testInfo() {
        XCTAssertEqual(p.parse("jam berapa sekarang"), .systemInfo(.time))
        XCTAssertEqual(p.parse("cek baterai"), .systemInfo(.battery))
        XCTAssertEqual(p.parse("sisa penyimpanan berapa"), .systemInfo(.disk))
    }

    func testNotesFilesShortcuts() {
        XCTAssertEqual(p.parse("buat catatan beli kopi besok"), .createNote("beli kopi besok"))
        XCTAssertEqual(p.parse("cari file laporan pajak"), .searchFiles("laporan pajak"))
        XCTAssertEqual(p.parse("jalankan shortcut Mode Fokus"), .runShortcut("Mode Fokus"))
        XCTAssertEqual(p.parse("jalankan workflow pagi"), .runWorkflow("pagi"))
    }

    func testRemember() {
        XCTAssertEqual(p.parse("ingat bahwa toko buka jam 8"), .remember("toko buka jam 8"))
    }

    func testTeachSkill() {
        let c = p.parse("setiap kali aku meminta laporan bisnis, buat ringkasan omzet, pengeluaran, dan keuntungan")
        XCTAssertEqual(c, .teachSkill(trigger: "laporan bisnis", instructions: "buat ringkasan omzet, pengeluaran, dan keuntungan"))
    }

    func testReminder() {
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 10, minute: 0))!
        if case .reminder(let text, let due) = p.parse("ingatkan aku besok jam 9 rapat tim", now: now) {
            XCTAssertEqual(text, "rapat tim")
            XCTAssertEqual(cal.component(.day, from: due!), 28)
            XCTAssertEqual(cal.component(.hour, from: due!), 9)
        } else { XCTFail() }
        if case .reminder(let text, let due) = p.parse("ingatkan aku dalam 10 menit angkat jemuran", now: now) {
            XCTAssertEqual(text, "angkat jemuran")
            XCTAssertEqual(due!.timeIntervalSince(now), 600, accuracy: 1)
        } else { XCTFail() }
        if case .reminder(_, let due) = p.parse("ingatkan aku jam 7 malam minum obat", now: now) {
            XCTAssertEqual(cal.component(.hour, from: due!), 19)
        } else { XCTFail() }
    }

    func testFreeQuestion() {
        XCTAssertEqual(p.parse("apa ibu kota Australia"), .askAI("apa ibu kota Australia"))
    }
}

final class ShortcutAndSettingsTests: XCTestCase {
    func testShortcutParse() {
        let s = KeyShortcut.parse("ctrl+space")
        XCTAssertNotNil(s)
        XCTAssertEqual(s?.keyCode, 49)
        XCTAssertNotNil(KeyShortcut.parse("opt+cmd+l"))
        XCTAssertNotNil(KeyShortcut.parse("Cmd + Shift + 1"))
        XCTAssertNil(KeyShortcut.parse("hyper+x"))
        XCTAssertNil(KeyShortcut.parse(""))
    }

    func testSettingsMergeKeepsOldValuesAndAddsDefaults() throws {
        // Simulasi pengaturan versi lama yang belum punya kolom baru.
        let old = #"{"sensitivity":0.8,"recognitionLocale":"en-US","chatgpt":{"bundleID":"x.y"}}"#.data(using: .utf8)!
        let s = SettingsStore.decodeMerged(old, defaultValue: AppSettings())
        XCTAssertEqual(s?.sensitivity, 0.8)
        XCTAssertEqual(s?.recognitionLocale, "en-US")
        XCTAssertEqual(s?.chatgpt.bundleID, "x.y")
        XCTAssertEqual(s?.chatgpt.webURL, "https://chatgpt.com/")
        XCTAssertEqual(s?.skydiveEnabled, false)
    }

    func testSettingsRoundTrip() {
        let d = UserDefaults(suiteName: "heylaras.test.\(UUID().uuidString)")!
        var s = AppSettings()
        s.customWakeWord = "oke komputer"
        s.alwaysOn = true
        SettingsStore.save(s, defaults: d)
        XCTAssertEqual(SettingsStore.load(defaults: d), s)
    }

    func testLabelMatcher() {
        let cfg = ChatGPTConfig()
        XCTAssertGreaterThan(cfg.voiceButton.score("start voice mode"), 0)
        XCTAssertEqual(cfg.voiceButton.score("dictate"), 0)
        XCTAssertEqual(cfg.voiceButton.score("end voice mode"), 0)
        XCTAssertGreaterThan(cfg.activeIndicator.score("end voice mode"), 0)
        XCTAssertGreaterThan(cfg.voiceButton.score("Mulai mode suara"), 0)
        XCTAssertEqual(cfg.voiceButton.score("Dikte"), 0)
    }

    func testDefaultsAreSafe() {
        let s = AppSettings()
        XCTAssertFalse(s.skydiveEnabled, "Skydive tidak boleh jadi bawaan")
        XCTAssertEqual(s.activeProvider, .chatgpt, "Provider bawaan harus ChatGPT Desktop Voice")
        XCTAssertFalse(s.wakePhrases.contains(.laras))
    }

    func testRedaction() {
        let s = LarasLog.redact("key sk-abcdefghijklmnop1234 dan AIzaSyA1234567890123456789012345 Bearer abcdefghijk123")
        XCTAssertFalse(s.contains("sk-abcdefghijklmnop1234"))
        XCTAssertFalse(s.contains("AIzaSyA1234567890123456789012345"))
        XCTAssertFalse(s.contains("abcdefghijk123"))
    }
}
