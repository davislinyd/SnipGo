import AppKit

extension NSEvent {
    /// `⌘` 或 `⌘⇧` 組合鍵；其他回傳 nil。
    var commandShortcut: (key: String, isShifted: Bool)? {
        let flags = modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift],
              let key = charactersIgnoringModifiers?.lowercased()
        else { return nil }
        return (key, flags.contains(.shift))
    }
}

extension NSTextView {
    /// App 沒有 Dock 圖示與可用的編輯選單，由視窗轉送編輯快捷鍵。不是編輯快捷鍵時回傳 nil。
    func performEditingShortcut(_ key: String, isShifted: Bool) -> Bool? {
        let action: Selector? = switch (key, isShifted) {
        case ("c", false): #selector(NSText.copy(_:))
        case ("v", false): #selector(NSText.paste(_:))
        case ("x", false): #selector(NSText.cut(_:))
        case ("a", false): #selector(NSText.selectAll(_:))
        case ("z", false): Selector(("undo:"))
        case ("z", true): Selector(("redo:"))
        default: nil
        }
        return action.map { NSApp.sendAction($0, to: nil, from: self) }
    }
}
