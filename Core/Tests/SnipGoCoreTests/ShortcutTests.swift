import Foundation
import Testing

@testable import SnipGoCore

struct ShortcutTests {
    @Test func symbolUsesSystemModifierOrder() {
        let shortcut = Shortcut(keyCode: 19, modifiers: [.command, .shift, .option, .control], key: "2")
        #expect(shortcut.symbol == "⌃⌥⇧⌘2")
        #expect(Shortcut(keyCode: 0, modifiers: [.command], key: "a").symbol == "⌘A")
    }

    @Test func requiresCommandOrControl() {
        #expect(Shortcut(keyCode: 19, modifiers: [.command], key: "2").isAllowed)
        #expect(Shortcut(keyCode: 19, modifiers: [.control, .option], key: "2").isAllowed)
        #expect(!Shortcut(keyCode: 19, modifiers: [.option, .shift], key: "2").isAllowed)
        #expect(!Shortcut(keyCode: 19, modifiers: [], key: "2").isAllowed)
    }

    @Test func roundTripsThroughJSON() throws {
        let shortcut = Shortcut(keyCode: 20, modifiers: [.command, .shift], key: "3")
        let decoded = try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(shortcut))
        #expect(decoded == shortcut)
    }
}
