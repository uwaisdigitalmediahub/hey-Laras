import XCTest
@testable import HeyLarasCore

final class ChatGPTAppTests: XCTestCase {
    func testOldSettingsDefaultToAutomaticSelection() throws {
        // Pengaturan v1.1 menyimpan bundleID com.openai.chat tanpa appSelection.
        let old = #"{"chatgpt":{"bundleID":"com.openai.chat","useDeepLink":true}}"#.data(using: .utf8)!
        let s = SettingsStore.decodeMerged(old, defaultValue: AppSettings())
        XCTAssertEqual(s?.chatgpt.appSelection, .auto)
        XCTAssertEqual(s?.chatgpt.unifiedVoiceShortcut, "ctrl+shift+v")
    }

    func testUnifiedVoiceShortcutParses() {
        let sc = KeyShortcut.parse(ChatGPTConfig().unifiedVoiceShortcut)
        XCTAssertNotNil(sc)
    }

    func testUnifiedMatchersIgnoreDictationAndEnd() {
        let c = ChatGPTConfig()
        XCTAssertGreaterThan(c.unifiedVoiceButton.score("Start voice chat"), 0)
        XCTAssertGreaterThan(c.unifiedVoiceButton.score("Voice mode"), 0)
        XCTAssertEqual(c.unifiedVoiceButton.score("Dictate"), 0)
        XCTAssertEqual(c.unifiedVoiceButton.score("End voice chat"), 0)
        XCTAssertEqual(c.unifiedVoiceButton.score("Voice settings"), 0)
        XCTAssertGreaterThan(c.unifiedActiveIndicator.score("End call"), 0)
        XCTAssertGreaterThan(c.unifiedEndButton.score("End call"), 0)
        XCTAssertEqual(c.unifiedEndButton.score("Mute microphone"), 0)
    }

    @MainActor
    func testCustomSelectionWithEmptyBundleFindsNothing() {
        var c = ChatGPTConfig()
        c.appSelection = .custom
        c.bundleID = ""
        XCTAssertEqual(ChatGPTController(config: c).candidates().count, 0)
        XCTAssertFalse(ChatGPTController(config: c).installation().installed)
    }
}
