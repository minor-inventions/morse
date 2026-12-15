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

    @Test("The two voice shortcuts switch off independently, without changing saved hold or tap keys")
    func independentActivation() {
        let dictation = KeyBindings(one: nil, separate: true, hold: .optionSpace, tap: .modifier(.rightOption))
        for talk in [false, true] {
            for ask in [false, true] {
                let keys = ListeningKeys(dictation: dictation, ask: .ask, dictationOn: talk, assistantOn: ask)
                #expect(keys.dictation.holdKey == (talk ? .optionSpace : nil))
                #expect(keys.dictation.tapKey == (talk ? .modifier(.rightOption) : nil))
                #expect(keys.ask.holdKey == (ask ? .askKey : nil))
                #expect(keys.enabled(.dictate) == talk && keys.enabled(.ask) == ask)
            }
        }
        #expect(dictation.holdKey == .optionSpace && dictation.tapKey == .modifier(.rightOption))
    }

    @Test("Switching layouts rechecks dormant keys without taking another feature’s shortcut")
    func switchLayout() {
        let saved = KeyBindings(one: .optionSpace, hold: .askKey, tap: .modifier(.rightOption))
        let split = saved.changingLayout(separate: true) {
            KeyClash.check($0, for: .dictate, keys: Self.keys, system: []) == nil
        }
        #expect(split.separate && split.hold == nil && split.tap == saved.tap)
        #expect(split.one == saved.one)
        let heard = ListeningKeys(dictation: split, ask: .ask, dictationOn: true, assistantOn: true)
        #expect(heard.ask == .ask)
        let single = split.changingLayout(separate: false) { $0 != .optionSpace }
        #expect(!single.separate && single.one == nil && single.tap == saved.tap)
        let first = KeyBindings.dictate.changingLayout(separate: true) { _ in true }
        #expect(first.hold == .optionSpace && first.tap == nil)
        #expect(first.changingLayout(separate: false) { _ in true }.one == .optionSpace)
    }

    @Test("Shortcut suggestions omit the current key and anything the recorder would reject")
    func suggestions() {
        for action in Action.allCases {
            let current = Self.keys[action]!.one!
            let all = action.suggestions(except: nil) { _ in true }
            #expect(all.first == current)
            #expect(Set(all).count == all.count)
            #expect(all.contains { $0.isLone })
            #expect(all.contains { !$0.isLone && $0 != current })
            let taken = all[1]
            let available = action.suggestions(except: current) { shortcut in
                KeyClash.check(shortcut, for: action, keys: Self.keys, system: [taken]) == nil
            }
            #expect(!available.contains(current))
            #expect(!available.contains(taken))
            #expect(!available.isEmpty)
            #expect(action.suggestions(except: nil) { _ in false }.isEmpty)
        }
    }

    @Test("Each action is the other's other")
    func other() {
        #expect(Action.dictate.other == .ask && Action.ask.other == .dictate)
    }
}
