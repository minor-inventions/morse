import Foundation
import Testing

@testable import MorseKeys

/// What the app says about the dictation keys, and which key the paste-last shortcut may use.
/// Names are passed in: the app names combinations by keyboard layout.
@Suite struct KeyBindingsHintTests {
    let rightOption = Shortcut.modifier(.rightOption)
    func name(_ key: Shortcut) -> String {
        switch key {
        case .optionSpace: "⌥Space"
        case .optionShiftV: "⌥⇧V"
        case .modifier(.rightOption): "Right ⌥"
        default: "?"
        }
    }

    @Test("One key: hold it or tap it")
    func oneKey() {
        #expect(KeyBindings.dictate.howTo(name) == "Hold ⌥Space and talk, or tap it to talk hands-free.")
    }

    @Test("Separate keys name each, capitalised")
    func twoKeys() {
        let keys = KeyBindings(one: nil, separate: true, hold: .optionSpace, tap: rightOption)
        #expect(keys.howTo(name) == "Hold ⌥Space and talk, or tap Right ⌥ to talk hands-free.")
    }

    @Test("Only a tap key: the sentence still starts with a capital")
    func tapOnly() {
        let keys = KeyBindings(one: nil, separate: true, hold: nil, tap: rightOption)
        #expect(keys.howTo(name) == "Tap Right ⌥ to talk hands-free.")
    }

    @Test("No key at all points to Settings")
    func noKey() {
        #expect(KeyBindings(one: nil).howTo(name) == "Set a dictation key in Settings.")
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

    @Test("Paste-last is off while a dictation key uses the same shortcut: dictation wins")
    func pasteLastClash() {
        #expect(KeyBindings.dictate.pasteLast(.optionShiftV) == .optionShiftV)
        #expect(KeyBindings.dictate.pasteLast(.optionSpace) == nil)
        #expect(KeyBindings.dictate.pasteLast(nil) == nil)
        let keys = KeyBindings(one: nil, separate: true, hold: .optionSpace, tap: .optionShiftV)
        #expect(keys.pasteLast(.optionShiftV) == nil)
    }
}
