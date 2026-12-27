import Foundation
import ApplicationServices
import AppKit

/// Pembungkus kecil untuk macOS Accessibility API.
public struct AXNode {
    public let element: AXUIElement

    public init(_ element: AXUIElement) { self.element = element }

    public static func application(pid: pid_t) -> AXNode {
        let el = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(el, 1.5)
        return AXNode(el)
    }

    public func attribute(_ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, name as CFString, &v)
        return err == .success ? v : nil
    }

    public func string(_ name: String) -> String? {
        guard let v = attribute(name) else { return nil }
        if let s = v as? String { return s }
        if let a = v as? NSAttributedString { return a.string }
        return nil
    }

    public func bool(_ name: String) -> Bool? { attribute(name) as? Bool }

    public var role: String { string(kAXRoleAttribute) ?? "" }
    public var subrole: String { string(kAXSubroleAttribute) ?? "" }
    public var title: String { string(kAXTitleAttribute) ?? "" }
    public var desc: String { string(kAXDescriptionAttribute) ?? "" }
    public var help: String { string(kAXHelpAttribute) ?? "" }
    public var identifier: String { string("AXIdentifier") ?? "" }
    public var roleDescription: String { string(kAXRoleDescriptionAttribute) ?? "" }
    public var isEnabled: Bool { bool(kAXEnabledAttribute) ?? true }

    /// Gabungan label yang bisa dibaca, huruf kecil.
    public var searchableLabel: String {
        [title, desc, help, identifier].filter { !$0.isEmpty }.joined(separator: " | ").lowercased()
    }

    public var children: [AXNode] {
        guard let v = attribute(kAXChildrenAttribute), let arr = v as? [AXUIElement] else { return [] }
        return arr.map(AXNode.init)
    }

    public var windows: [AXNode] {
        guard let v = attribute(kAXWindowsAttribute), let arr = v as? [AXUIElement] else { return [] }
        return arr.map(AXNode.init)
    }

    public var menuBar: AXNode? {
        guard let v = attribute(kAXMenuBarAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXNode(v as! AXUIElement)
    }

    public var focusedWindow: AXNode? {
        guard let v = attribute(kAXFocusedWindowAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXNode(v as! AXUIElement)
    }

    public var frame: CGRect? {
        guard let pv = attribute(kAXPositionAttribute), let sv = attribute(kAXSizeAttribute) else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { return nil }
        AXValueGetValue(pv as! AXValue, .cgPoint, &p)
        AXValueGetValue(sv as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    public var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success, let arr = names as? [String] else { return [] }
        return arr
    }

    @discardableResult
    public func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(element, action as CFString)
    }

    @discardableResult
    public func setBool(_ name: String, _ value: Bool) -> AXError {
        AXUIElementSetAttributeValue(element, name as CFString, value as CFBoolean)
    }

    /// Menelusuri pohon UI secara terbatas (kedalaman dan jumlah simpul).
    public func walk(maxDepth: Int = 30, maxNodes: Int = 6000, skipMenuBar: Bool = true, _ visit: (AXNode, Int) -> Bool) {
        var count = 0
        func go(_ n: AXNode, _ depth: Int) -> Bool {
            count += 1
            if count > maxNodes { return false }
            if !visit(n, depth) { return false }
            if depth >= maxDepth { return true }
            for c in n.children {
                if skipMenuBar && c.role == kAXMenuBarRole { continue }
                if !go(c, depth + 1) { return false }
            }
            return true
        }
        _ = go(self, 0)
    }
}

public enum AXPermission {
    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Menampilkan permintaan izin Aksesibilitas dari macOS.
    @discardableResult
    public static func requestPrompt() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}

/// Pencarian elemen berdasarkan pola label.
public struct AXLabelMatcher: Codable, Equatable, Sendable {
    public var include: [String]
    public var exclude: [String]

    public init(include: [String], exclude: [String] = []) {
        self.include = include; self.exclude = exclude
    }

    /// 0 = tidak cocok. Makin tinggi makin cocok.
    public func score(_ label: String) -> Int {
        let l = label.lowercased()
        guard !l.isEmpty else { return 0 }
        for e in exclude where !e.isEmpty && l.contains(e.lowercased()) { return 0 }
        var best = 0
        for (i, p) in include.enumerated() where !p.isEmpty {
            if l.contains(p.lowercased()) { best = max(best, 100 - i) }
        }
        return best
    }
}

/// Tombol dan elemen yang bisa ditekan.
public let axPressableRoles: Set<String> = [kAXButtonRole, "AXPopUpButton", kAXCheckBoxRole, kAXRadioButtonRole, "AXMenuButton", kAXImageRole, kAXLinkRole, kAXStaticTextRole, kAXGroupRole, kAXMenuItemRole, kAXRowRole, kAXCellRole]

public struct AXCandidate {
    public let node: AXNode
    public let label: String
    public let role: String
    public let score: Int
}

public enum AXFinder {
    public static func candidates(in root: AXNode, matcher: AXLabelMatcher, roles: Set<String> = axPressableRoles, maxNodes: Int = 6000) -> [AXCandidate] {
        var out: [AXCandidate] = []
        root.walk(maxNodes: maxNodes) { node, _ in
            let role = node.role
            guard roles.contains(role) else { return true }
            let label = node.searchableLabel
            let s = matcher.score(label)
            if s > 0 {
                // Tombol asli diutamakan dibanding grup/teks.
                let bonus = role == kAXButtonRole ? 20 : (role == kAXMenuItemRole ? 10 : 0)
                out.append(AXCandidate(node: node, label: label, role: role, score: s + bonus))
            }
            return true
        }
        return out.sorted { $0.score > $1.score }
    }

    /// Ringkasan pohon UI untuk diagnostik. Hanya peran dan label tombol/menu;
    /// isi teks percakapan (AXValue) tidak dibaca.
    public static func dump(_ root: AXNode, maxNodes: Int = 3000, interestingOnly: Bool = true) -> String {
        var lines: [String] = []
        root.walk(maxNodes: maxNodes, skipMenuBar: false) { node, depth in
            let role = node.role
            let label = [node.title, node.desc, node.help, node.identifier].filter { !$0.isEmpty }
            let interesting: Set<String> = [kAXButtonRole, "AXPopUpButton", kAXCheckBoxRole, kAXMenuItemRole, kAXMenuBarItemRole, "AXMenuButton", kAXRadioButtonRole, kAXWindowRole, kAXLinkRole, "AXTabGroup", kAXToolbarRole]
            if !interestingOnly || interesting.contains(role) {
                let indent = String(repeating: "  ", count: min(depth, 20))
                let en = node.isEnabled ? "" : " (nonaktif)"
                let acts = node.actions.contains(kAXPressAction) ? " [AXPress]" : ""
                lines.append("\(indent)\(role)\(en)\(acts): \(label.joined(separator: " | "))")
            }
            return true
        }
        return lines.joined(separator: "\n")
    }
}
