import XCTest
@testable import HeyLarasCore

final class WakeWordMatcherTests: XCTestCase {
    let m = WakeWordMatcher(enabled: [.heyLaras, .haloLaras, .haiLaras], sensitivity: 0.5)

    func testBasicPhrases() {
        XCTAssertEqual(m.match("Hey Laras")?.phrase, "Hey Laras")
        XCTAssertEqual(m.match("halo laras")?.phrase, "Halo Laras")
        XCTAssertEqual(m.match("Hai, Laras!")?.phrase, "Hai Laras")
        XCTAssertEqual(m.match("Hello Laras")?.phrase, "Halo Laras")
        XCTAssertEqual(m.match("Hey Lara's")?.phrase, "Hey Laras")
        XCTAssertEqual(m.match("hey lara s")?.phrase, "Hey Laras")
    }

    func testJoinedGreetingAndName() {
        let m = WakeWordMatcher(enabled: [.heyLaras, .haloLaras, .haiLaras], sensitivity: 0.5)
        XCTAssertEqual(m.match("Heylaras")?.phrase, "Hey Laras")
        XCTAssertEqual(m.match("hailaras buka skydive")?.remainder, "buka skydive")
        XCTAssertNil(m.match("pelaras"))
    }

    func testRemainder() {
        XCTAssertEqual(m.match("Hey Laras, buka Skydive")?.remainder, "buka skydive")
        XCTAssertEqual(m.match("Hey Laras")?.remainder, "")
    }

    func testRejectsOrdinarySpeech() {
        XCTAssertNil(m.match("Hari ini cuaca cerah sekali"))
        XCTAssertNil(m.match("Lara sedang makan"))
        XCTAssertNil(m.match("Laras sudah pulang belum"))       // "Laras" saja tidak aktif
        XCTAssertNil(m.match("Hey Lisa"))
        XCTAssertNil(m.match("jualan kita laris manis"))
        XCTAssertNil(m.match(""))
    }

    func testWeakNamesNeedGreeting() {
        XCTAssertNotNil(m.match("hey Laura"))   // salah dengar umum dari pengenal en-US
        XCTAssertNil(m.match("Laura pergi ke pasar"))
    }

    func testGreetingFarFromStartIsIgnored() {
        XCTAssertNil(m.match("tadi aku bilang ke teman hey laras itu lucu"))
    }

    func testBareLarasOnlyAtStart() {
        let bare = WakeWordMatcher(enabled: [.laras], sensitivity: 0.5)
        XCTAssertEqual(bare.match("Laras, bantu aku mengendalikan komputer")?.remainder, "bantu aku mengendalikan komputer")
        XCTAssertNil(bare.match("kemarin aku ketemu laras di kantor"))
        XCTAssertNotNil(bare.match("eh laras"))
    }

    func testDisabledPhrase() {
        let onlyHalo = WakeWordMatcher(enabled: [.haloLaras], sensitivity: 0.5)
        XCTAssertNil(onlyHalo.match("Hey Laras"))
        XCTAssertNotNil(onlyHalo.match("Halo Laras"))
    }

    func testCustomWakeWord() {
        let c = WakeWordMatcher(enabled: [.custom], customPhrase: "Oke Komputer", sensitivity: 0.5)
        XCTAssertEqual(c.match("oke komputer buka safari")?.remainder, "buka safari")
        XCTAssertNil(c.match("oke kompor"))
        let fuzzy = WakeWordMatcher(enabled: [.custom], customPhrase: "Oke Komputer", sensitivity: 0.7)
        XCTAssertNotNil(fuzzy.match("oke komputr"))
    }

    func testAliases() {
        let a = WakeWordMatcher(enabled: [.heyLaras], aliases: ["Larasati"], sensitivity: 0.5)
        XCTAssertNotNil(a.match("hey larasati"))
    }

    func testHighSensitivityFuzzy() {
        let hi = WakeWordMatcher(enabled: [.heyLaras], sensitivity: 0.8)
        XCTAssertNotNil(hi.match("hey larat"))
        let lo = WakeWordMatcher(enabled: [.heyLaras], sensitivity: 0.3)
        XCTAssertNil(lo.match("hey larat"))
    }

    func testNormalize() {
        XCTAssertEqual(WakeWordMatcher.normalize("  Hé, LÁRAS!! "), "he laras")
        XCTAssertEqual(WakeWordMatcher.levenshtein("laras", "lara"), 1)
    }
}

final class VADTests: XCTestCase {
    func testDetectsSpeechAndSilence() {
        let v = VoiceActivityDetector(sensitivity: 0.5, initialNoiseFloorDB: -60)
        var events: [VADEvent] = []
        for _ in 0..<20 { if let e = v.process(levelDB: -62, durationMs: 100) { events.append(e) } }
        XCTAssertTrue(events.isEmpty)
        for _ in 0..<5 { if let e = v.process(levelDB: -25, durationMs: 100) { events.append(e) } }
        XCTAssertEqual(events, [.speechStarted])
        for _ in 0..<10 { if let e = v.process(levelDB: -62, durationMs: 100) { events.append(e) } }
        XCTAssertEqual(events, [.speechStarted, .speechEnded])
    }

    func testShortClickIgnored() {
        let v = VoiceActivityDetector(sensitivity: 0.5, initialNoiseFloorDB: -60)
        XCTAssertNil(v.process(levelDB: -20, durationMs: 50))
        XCTAssertNil(v.process(levelDB: -62, durationMs: 100))
        XCTAssertFalse(v.isSpeaking)
    }

    func testNoiseFloorAdapts() {
        let v = VoiceActivityDetector(sensitivity: 0.5, initialNoiseFloorDB: -60)
        for _ in 0..<400 { _ = v.process(levelDB: -50, durationMs: 100) }
        XCTAssertGreaterThan(v.noiseFloorDB, -55)
        // Pada ruangan bising, suara -45 dBFS tidak dianggap ucapan.
        XCTAssertGreaterThan(v.thresholdDB, -45)
    }

    func testConstantLoudNoiseDoesNotBlockDetection() {
        // Ruangan dengan kebisingan -40 dBFS terus-menerus (di atas ambang awal).
        let v = VoiceActivityDetector(sensitivity: 0.5, initialNoiseFloorDB: -60)
        var events: [VADEvent] = []
        for _ in 0..<150 { if let e = v.process(levelDB: -40, durationMs: 100) { events.append(e) } }
        XCTAssertFalse(v.isSpeaking, "kebisingan tetap tidak boleh dianggap bicara terus")
        XCTAssertGreaterThan(v.noiseFloorDB, -44)
        events.removeAll()
        // Lalu orang berbicara lebih keras dari kebisingan.
        for _ in 0..<6 { if let e = v.process(levelDB: -22, durationMs: 100) { events.append(e) } }
        XCTAssertEqual(events, [.speechStarted])
        for _ in 0..<10 { if let e = v.process(levelDB: -40, durationMs: 100) { events.append(e) } }
        XCTAssertEqual(events, [.speechStarted, .speechEnded])
    }

    func testNormalSpeechWithPausesKeepsLowFloor() {
        let v = VoiceActivityDetector(sensitivity: 0.5, initialNoiseFloorDB: -60)
        for _ in 0..<30 { _ = v.process(levelDB: -62, durationMs: 100) }
        // Bicara 6 detik dengan jeda antarkata.
        for i in 0..<60 { _ = v.process(levelDB: i % 4 == 0 ? -61 : -25, durationMs: 100) }
        XCTAssertLessThan(v.noiseFloorDB, -50)
    }

    func testSensitivityLowersThreshold() {
        let lo = VoiceActivityDetector(sensitivity: 0.1, initialNoiseFloorDB: -60)
        let hi = VoiceActivityDetector(sensitivity: 0.9, initialNoiseFloorDB: -60)
        XCTAssertLessThan(hi.thresholdDB, lo.thresholdDB)
    }

    func testRMS() {
        XCTAssertEqual(VoiceActivityDetector.rmsDB([Float](repeating: 1, count: 100)), 0, accuracy: 0.01)
        XCTAssertEqual(VoiceActivityDetector.rmsDB([Float](repeating: 0.1, count: 100)), -20, accuracy: 0.01)
        XCTAssertEqual(VoiceActivityDetector.rmsDB([Float](repeating: 0, count: 10)), -120)
    }

    func testRingBuffer() {
        var r = TimedRingBuffer<Int>(capacityMs: 300)
        for i in 0..<10 { r.append(i, ms: 100) }
        XCTAssertEqual(r.drain(), [7, 8, 9])
        XCTAssertTrue(r.items.isEmpty)
    }
}

final class StateMachineTests: XCTestCase {
    func testHappyPath() {
        let path: [LarasState] = [.standby, .listening, .wakeWordDetected, .launching, .connecting, .conversationActive, .conversationEnded, .listening, .standby]
        for (a, b) in zip(path, path.dropFirst()) {
            XCTAssertTrue(LarasStateMachine.canTransition(from: a, to: b), "\(a.title) → \(b.title)")
        }
    }

    func testRecoveryAlwaysAllowed() {
        for s in [LarasState.launching, .connecting, .conversationActive, .thinking] {
            XCTAssertTrue(LarasStateMachine.canTransition(from: s, to: .standby))
            XCTAssertTrue(LarasStateMachine.canTransition(from: s, to: .error("x")))
            XCTAssertTrue(LarasStateMachine.canTransition(from: s, to: .muted))
        }
    }

    func testInvalid() {
        XCTAssertFalse(LarasStateMachine.canTransition(from: .standby, to: .conversationActive))
        XCTAssertFalse(LarasStateMachine.canTransition(from: .muted, to: .conversationEnded))
    }

    func testWakeWordOnlyInIdleStates() {
        XCTAssertTrue(LarasState.standby.allowsWakeWord)
        XCTAssertFalse(LarasState.conversationActive.allowsWakeWord)
        XCTAssertFalse(LarasState.muted.allowsWakeWord)
    }
}
