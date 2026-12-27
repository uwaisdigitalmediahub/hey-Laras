import Foundation
import CoreGraphics
import Carbon.HIToolbox

/// Pintasan keyboard yang bisa diketik pengguna, mis. "ctrl+space" atau "cmd+shift+1".
public struct KeyShortcut: Equatable, Codable, Sendable {
    public var keyCode: CGKeyCode
    public var flags: UInt64 // CGEventFlags.rawValue
    public var text: String

    static let keyMap: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
        "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
        "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
        "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "space": kVK_Space, "spasi": kVK_Space, "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab,
        "esc": kVK_Escape, "escape": kVK_Escape, ".": kVK_ANSI_Period, "period": kVK_ANSI_Period,
        ",": kVK_ANSI_Comma, "/": kVK_ANSI_Slash, ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote,
        "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
        "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow
    ]

    public static func parse(_ text: String) -> KeyShortcut? {
        let parts = text.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init)
        guard let keyName = parts.last, let code = keyMap[keyName] else { return nil }
        var flags: CGEventFlags = []
        for m in parts.dropLast() {
            switch m {
            case "cmd", "command", "⌘": flags.insert(.maskCommand)
            case "ctrl", "control", "⌃": flags.insert(.maskControl)
            case "opt", "option", "alt", "⌥": flags.insert(.maskAlternate)
            case "shift", "⇧": flags.insert(.maskShift)
            case "fn": flags.insert(.maskSecondaryFn)
            default: return nil
            }
        }
        return KeyShortcut(keyCode: CGKeyCode(code), flags: flags.rawValue, text: text)
    }

    /// Modifier Carbon untuk RegisterEventHotKey.
    public var carbonModifiers: UInt32 {
        let f = CGEventFlags(rawValue: flags)
        var m: UInt32 = 0
        if f.contains(.maskCommand) { m |= UInt32(cmdKey) }
        if f.contains(.maskAlternate) { m |= UInt32(optionKey) }
        if f.contains(.maskControl) { m |= UInt32(controlKey) }
        if f.contains(.maskShift) { m |= UInt32(shiftKey) }
        return m
    }

    /// Mengirim pintasan. Butuh izin Aksesibilitas.
    public func post(toPid pid: pid_t? = nil) -> Bool {
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else { return false }
        let f = CGEventFlags(rawValue: flags)
        down.flags = f
        up.flags = f
        if let pid {
            down.postToPid(pid); up.postToPid(pid)
        } else {
            down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        }
        return true
    }
}

/// Pintasan global aplikasi (tanpa izin tambahan), memakai Carbon RegisterEventHotKey.
public final class HotKeyCenter {
    public static let shared = HotKeyCenter()
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var installed = false

    @discardableResult
    public func register(id: UInt32, shortcut: KeyShortcut, handler: @escaping () -> Void) -> Bool {
        install()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hk = EventHotKeyID(signature: OSType(0x4C415253), id: id) // 'LARS'
        let st = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers, hk, GetApplicationEventTarget(), 0, &ref)
        guard st == noErr, let ref else {
            LarasLog.shared.warn("hotkey", "Pintasan \(shortcut.text) tidak bisa didaftarkan (mungkin dipakai aplikasi lain)")
            return false
        }
        refs[id] = ref
        handlers[id] = handler
        return true
    }

    public func unregister(id: UInt32) {
        if let r = refs[id] { UnregisterEventHotKey(r) }
        refs[id] = nil
        handlers[id] = nil
    }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            if st == noErr {
                let id = hk.id
                DispatchQueue.main.async { HotKeyCenter.shared.fire(id) }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
