import Foundation
import Testing

@testable import MorseKeys

/// What the app says about the dictation keys.
/// Names are passed in: the app names combinations by keyboard layout.
@Suite struct KeyBindingsHintTests {
    let rightOption = Shortcut.modifier(.rightOption)
    func name(_ key: Shortcut) -> String {
        switch key {
        case .optionSpace: "⌥Space"
        case .modifier(.rightOption): "Right ⌥"
        default: "?"
        }
    }

    @Test("Hints name only the configured shortcuts")
    func hints() {
        let tap = KeyBindings(one: nil, separate: true, hold: nil, tap: rightOption)
        let both = KeyBindings(one: nil, separate: true, hold: .optionSpace, tap: rightOption)
        #expect(KeyBindings.dictate.howTo(name).contains("⌥Space"))
        #expect(both.howTo(name).contains("⌥Space") && both.howTo(name).contains("Right ⌥"))
        #expect(tap.howTo(name).hasPrefix("Tap Right ⌥"))
        #expect(KeyBindings(one: nil).howTo(name).contains("Settings"))
    }

    @Test("The key to hold and the key to tap fall back to the one key")
    func holdAndTapKeys() {
        #expect(KeyBindings.dictate.holdKey == .optionSpace)
        #expect(KeyBindings.dictate.tapKey == .optionSpace)
        let keys = KeyBindings(one: nil, separate: true, hold: .optionSpace, tap: rightOption)
        #expect(keys.holdKey == .optionSpace)
        #expect(keys.tapKey == rightOption)
        #expect(KeyBindings(one: nil).holdKey == nil)
    }
}
