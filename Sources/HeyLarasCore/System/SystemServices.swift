import Foundation
import AppKit
import IOKit.pwr_mgt
import ServiceManagement
import AVFoundation
import Speech
import Darwin
import CoreServices
import EventKit

/// Mencegah Mac tidur (system sleep) saat mode Always On. Layar tetap boleh mati.
public final class PowerManager {
    private var assertionID: IOPMAssertionID = 0
    public private(set) var isPreventingSleep = false

    public init() {}

    public func setPreventSleep(_ on: Bool) {
        if on == isPreventingSleep { return }
        if on {
            let reason = "Hey Laras Always On: menunggu wake word" as CFString
            let st = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &assertionID)
            isPreventingSleep = st == kIOReturnSuccess
            LarasLog.shared.info("power", isPreventingSleep ? "Always On aktif: Mac tidak akan tidur otomatis (layar boleh mati)" : "Gagal mencegah sleep (kode \(st))")
        } else {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            isPreventingSleep = false
            LarasLog.shared.info("power", "Always On dimatikan")
        }
    }

    deinit { if isPreventingSleep { IOPMAssertionRelease(assertionID) } }
}

/// Buka otomatis saat login, memakai SMAppService (macOS 13+).
public enum LoginItem {
    public static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    public static var statusText: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "Aktif"
        case .notRegistered: return "Tidak aktif"
        case .requiresApproval: return "Perlu disetujui di Pengaturan Sistem > Umum > Item Login"
        case .notFound: return "Tidak ditemukan (pindahkan Hey Laras ke folder Applications)"
        @unknown default: return "Tidak diketahui"
        }
    }
    @discardableResult
    public static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// Memantau kunci layar, layar mati, sleep dan wake.
@MainActor
public final class SystemEventMonitor {
    public var onLockChange: ((Bool) -> Void)?
    public var onWillSleep: (() -> Void)?
    public var onDidWake: (() -> Void)?
    public var onScreensSleep: ((Bool) -> Void)?
    public private(set) var isLocked = false
    public private(set) var screensAsleep = false
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    public init() {
        isLocked = SystemEventMonitor.currentlyLocked()
        let dnc = DistributedNotificationCenter.default()
        let ws = NSWorkspace.shared.notificationCenter
        add(dnc, "com.apple.screenIsLocked") { [weak self] in self?.isLocked = true; self?.onLockChange?(true) }
        add(dnc, "com.apple.screenIsUnlocked") { [weak self] in self?.isLocked = false; self?.onLockChange?(false) }
        add(ws, NSWorkspace.willSleepNotification.rawValue) { [weak self] in self?.onWillSleep?() }
        add(ws, NSWorkspace.didWakeNotification.rawValue) { [weak self] in self?.onDidWake?() }
        add(ws, NSWorkspace.screensDidSleepNotification.rawValue) { [weak self] in self?.screensAsleep = true; self?.onScreensSleep?(true) }
        add(ws, NSWorkspace.screensDidWakeNotification.rawValue) { [weak self] in self?.screensAsleep = false; self?.onScreensSleep?(false) }
    }

    private func add(_ center: NotificationCenter, _ name: String, _ block: @escaping @MainActor () -> Void) {
        let t = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { block() }
        }
        tokens.append((center, t))
    }

    public static func currentlyLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? ((dict["CGSSessionScreenIsLocked"] as? Int) == 1)
    }
}

/// Pemakaian CPU dan RAM proses Hey Laras sendiri.
public final class ProcessStats {
    private var lastCPU: Double = 0
    private var lastWall = Date()
    public init() { lastCPU = ProcessStats.cpuSeconds() }

    public static func cpuSeconds() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        let user = Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6
        let sys = Double(u.ru_stime.tv_sec) + Double(u.ru_stime.tv_usec) / 1e6
        return user + sys
    }

    /// Persentase CPU sejak pemanggilan terakhir (100% = satu inti penuh).
    public func cpuPercent() -> Double {
        let now = Date()
        let cpu = ProcessStats.cpuSeconds()
        let wall = now.timeIntervalSince(lastWall)
        defer { lastCPU = cpu; lastWall = now }
        guard wall > 0.05 else { return 0 }
        return max(0, (cpu - lastCPU) / wall * 100)
    }

    /// Memori fisik (phys_footprint) dalam MB, sama seperti di Monitor Aktivitas.
    public static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}

public enum PermissionState: String, Sendable {
    case granted = "Diizinkan"
    case denied = "Ditolak"
    case notDetermined = "Belum ditanya"
    case restricted = "Dibatasi"
    case unknown = "Tidak diketahui"
}

public enum Permissions {
    public static var microphone: PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .unknown
        }
    }

    public static var speech: PermissionState {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .unknown
        }
    }

    public static var accessibility: PermissionState { AXPermission.isTrusted ? .granted : .notDetermined }

    public static var reminders: PermissionState {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        case .writeOnly: return .granted
        @unknown default: return .unknown
        }
    }

    public static func requestReminders() async -> Bool {
        (try? await EKEventStore().requestFullAccessToReminders()) ?? false
    }

    public static func requestMicrophone() async -> Bool {
        await withCheckedContinuation { c in AVCaptureDevice.requestAccess(for: .audio) { c.resume(returning: $0) } }
    }

    public static func requestSpeech() async -> Bool {
        await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
    }

    /// Izin Otomatisasi (Apple Events) ke aplikasi lain.
    public static func automation(bundleID: String, ask: Bool) -> PermissionState {
        let desc = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let aeDesc = desc.aeDesc else { return .unknown }
        let st = AEDeterminePermissionToAutomateTarget(aeDesc, typeWildCard, typeWildCard, ask)
        switch st {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notDetermined
        default: return .unknown // mis. aplikasi target tidak berjalan (-600)
        }
    }

    public enum Pane: String {
        case microphone = "Privacy_Microphone"
        case speech = "Privacy_SpeechRecognition"
        case accessibility = "Privacy_Accessibility"
        case automation = "Privacy_Automation"
        case reminders = "Privacy_Reminders"
        case loginItems = "LoginItems"
    }

    public static func openSettings(_ pane: Pane) {
        let s: String
        if pane == .loginItems {
            s = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        } else {
            s = "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)"
        }
        if let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }
}

/// Suara balasan singkat (TTS lokal macOS).
@MainActor
public final class SpeechOutput: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    public var voiceIdentifier: String = ""
    public var languageCode: String = "id-ID"
    public var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    public var volume: Float = 1.0
    private var finish: ((Bool) -> Void)?
    private var currentID: ObjectIdentifier?
    public var isSpeaking: Bool { synth.isSpeaking }

    public override init() {
        super.init()
        synth.delegate = self
    }

    public static func voices(language prefix: String? = nil) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { prefix == nil || $0.language.hasPrefix(prefix!) }
            .sorted { $0.name < $1.name }
    }

    public func speak(_ text: String, completion: ((Bool) -> Void)? = nil) {
        stop()
        let u = AVSpeechUtterance(string: text)
        if !voiceIdentifier.isEmpty, let v = AVSpeechSynthesisVoice(identifier: voiceIdentifier) {
            u.voice = v
        } else {
            u.voice = AVSpeechSynthesisVoice(language: languageCode) ?? AVSpeechSynthesisVoice(language: "en-US")
        }
        u.rate = rate
        u.volume = volume
        finish = completion
        currentID = ObjectIdentifier(u)
        synth.speak(u)
    }

    /// Menunggu sampai selesai bicara. true = selesai, false = dihentikan.
    public func speakAndWait(_ text: String) async -> Bool {
        await withCheckedContinuation { c in speak(text) { c.resume(returning: $0) } }
    }

    public func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        currentID = nil
        let f = finish; finish = nil
        f?(false)
    }

    private func done(_ id: ObjectIdentifier, _ ok: Bool) {
        guard currentID == id else { return }
        currentID = nil
        let f = finish; finish = nil
        f?(ok)
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.done(id, true) }
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.done(id, false) }
    }
}
