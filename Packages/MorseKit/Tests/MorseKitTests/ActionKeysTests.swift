import Testing

@testable import MorseKeys

/// docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md: dictation and the
/// assistant each have their own keys, checked against each other and macOS.
@Suite struct ActionKeysTests {
    static let controlSpace = Shortcut.combo(key: 49, modifiers: .control)
    static let keys: [Action: KeyBindings] = [.dictate: .dictate, .ask: .ask]

    @Test("The other action's key is refused, named by whose it is")
    func otherActionClash() {
        #expect(KeyClash.check(.askKey, for: .dictate, keys: Self.keys, system: []) == .other(.ask))
        #expect(KeyClash.check(.optionSpace, for: .ask, keys: Self.keys, system: []) == .other(.dictate))
    }

    @Test("Each of the other action's separate keys counts")
    func separateKeysClash() {
        var keys = Self.keys
        keys[.dictate] = KeyBindings(
            one: .optionSpace, separate: true, hold: .modifier(.rightOption), tap: .optionSpace)
        #expect(KeyClash.check(.modifier(.rightOption), for: .ask, keys: keys, system: []) == .other(.dictate))
    }

    @Test("A key the other action only keeps for its other layout isn't a clash")
    func inactiveKeyIsFree() {
        var keys = Self.keys
        keys[.dictate] = KeyBindings(one: .optionSpace, separate: false, hold: .modifier(.rightOption))
        #expect(KeyClash.check(.modifier(.rightOption), for: .ask, keys: keys, system: []) == nil)
    }

    @Test("macOS's own shortcuts are refused")
    func systemClash() {
        #expect(KeyClash.check(Self.controlSpace, for: .ask, keys: Self.keys, system: [Self.controlSpace]) == .system)
    }

    @Test("The action's own key, a free combination and a lone modifier are all fine")
    func noClash() {
        #expect(KeyClash.check(.optionSpace, for: .dictate, keys: Self.keys, system: []) == nil)
        #expect(KeyClash.check(Self.controlSpace, for: .ask, keys: Self.keys, system: []) == nil)
        // Right ⌥ alone only counts with nothing else pressed, so ⌥⇧Space doesn't clash with it.
        #expect(KeyClash.check(.modifier(.rightOption), for: .dictate, keys: Self.keys, system: []) == nil)
    }

    @Test("The assistant starts at ⌥⇧Space, or with no key when dictation already uses it")
    func askDefault() {
        #expect(KeyBindings.askDefault(dictation: .dictate) == .ask)
        #expect(KeyBindings.askDefault(dictation: KeyBindings(one: .askKey)).one == nil)
        let separate = KeyBindings(one: .optionSpace, separate: true, hold: .optionSpace, tap: .askKey)
        #expect(KeyBindings.askDefault(dictation: separate).active.isEmpty)
    }

    @Test("Keys shared by both actions stay with the first")
    func without() {
        let shared = KeyBindings(one: .optionSpace, separate: true, hold: .optionSpace, tap: .askKey)
        let left = shared.without(KeyBindings.dictate.active.values)
        #expect(left.hold == nil && left.one == nil && left.tap == .askKey)
    }

    @Test("Each action is the other's other")
    func other() {
        #expect(Action.dictate.other == .ask && Action.ask.other == .dictate)
    }
}
