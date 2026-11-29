import AppKit
import Carbon.HIToolbox
import SnipGoCore
import SwiftUI

enum CaptureAction: CaseIterable {
    case selection, fullScreen

    var title: String {
        switch self {
        case .selection: String(localized: "框選／視窗截圖")
        case .fullScreen: String(localized: "全螢幕截圖")
        }
    }

    var defaultShortcut: Shortcut {
        switch self {
        case .selection: Shortcut(keyCode: UInt16(kVK_ANSI_2), modifiers: [.command, .shift], key: "2")
        case .fullScreen: Shortcut(keyCode: UInt16(kVK_ANSI_1), modifiers: [.command, .shift], key: "1")
        }
    }

    private var defaultsKey: String {
        switch self {
        case .selection: "selectionShortcut"
        case .fullScreen: "fullScreenShortcut"
        }
    }

    var savedShortcut: Shortcut {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data)
        else { return defaultShortcut }
        return shortcut
    }

    func save(_ shortcut: Shortcut) {
        if shortcut == defaultShortcut {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        } else {
            UserDefaults.standard.set(try? JSONEncoder().encode(shortcut), forKey: defaultsKey)
        }
    }
}

extension Shortcut {
    private static let carbonMasks: [(Modifiers, Int)] = [
        (.command, cmdKey), (.shift, shiftKey), (.option, optionKey), (.control, controlKey),
    ]

    init(_ event: NSEvent) {
        let flags = event.modifierFlags
        var modifiers: Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        // 不套修飾鍵取字，否則 ⇧1 會顯示成「!」。
        let key = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        self.init(keyCode: event.keyCode, modifiers: modifiers, key: key)
    }

    var carbonModifiers: Int {
        Self.carbonMasks.filter { modifiers.contains($0.0) }.reduce(0) { $0 | $1.1 }
    }

    var keyEquivalent: KeyEquivalent { KeyEquivalent(Character(key.lowercased().first.map(String.init) ?? " ")) }

    var eventModifiers: SwiftUI.EventModifiers {
        var result: SwiftUI.EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        return result
    }

    /// 已啟用的系統快捷鍵（截圖、Spotlight 等）會先被系統攔走，SnipGo 收不到。
    var conflictsWithSystem: Bool {
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr,
              let hotKeys = array?.takeRetainedValue() as? [[String: Any]]
        else { return false }
        let mask = cmdKey | shiftKey | optionKey | controlKey
        return hotKeys.contains {
            $0[kHISymbolicHotKeyEnabled as String] as? Bool == true
                && $0[kHISymbolicHotKeyCode as String] as? Int == Int(keyCode)
                && ($0[kHISymbolicHotKeyModifiers as String] as? Int ?? 0) & mask == carbonModifiers
        }
    }
}
