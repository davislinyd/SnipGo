/// 全域快捷鍵組合。`keyCode` 是虛擬鍵碼（與 `NSEvent.keyCode` 相同），`key` 只供顯示。
public struct Shortcut: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Equatable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let command = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let control = Modifiers(rawValue: 1 << 3)
    }

    public var keyCode: UInt16
    public var modifiers: Modifiers
    public var key: String

    public init(keyCode: UInt16, modifiers: Modifiers, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// 例如「⌘⇧2」，修飾鍵依系統選單的順序。
    public var symbol: String {
        let parts: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return parts.filter { modifiers.contains($0.0) }.map(\.1).joined() + key.uppercased()
    }

    /// 須含 ⌘ 或 ⌃：單用 ⌥ 會與縮圖卡片的快捷鍵衝突，沒有修飾鍵會吃掉一般輸入。
    public var isAllowed: Bool { !modifiers.isDisjoint(with: [.command, .control]) }
}
