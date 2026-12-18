import Testing

@testable import MorseKeys

/// Dictation's keys: switching layouts and the suggestions the recorder offers.
@Suite struct ActionKeysTests {
    static let controlSpace = Shortcut.combo(key: 49, modifiers: .control)
    static let rightCommand = Shortcut.modifier(.rightCommand)

    @Test("Switching layouts rechecks dormant keys against what's refused")
    func switchLayout() {
        let saved = KeyBindings(one: .optionSpace, hold: Self.rightCommand, tap: .modifier(.rightOption))
        let split = saved.changingLayout(separate: true) { $0 != Self.rightCommand }
        #expect(split.separate && split.hold == nil && split.tap == saved.tap)
        #expect(split.one == saved.one)
        let single = split.changingLayout(separate: false) { $0 != .optionSpace }
        #expect(!single.separate && single.one == nil && single.tap == saved.tap)
        let first = KeyBindings.dictate.changingLayout(separate: true) { _ in true }
        #expect(first.hold == .optionSpace && first.tap == nil)
        #expect(first.changingLayout(separate: false) { _ in true }.one == .optionSpace)
    }

    @Test("Shortcut suggestions omit the current key and anything the recorder would reject")
    func suggestions() {
        let current = KeyBindings.dictate.one!
        let all = Action.dictate.suggestions(except: nil) { _ in true }
        #expect(all.first == current)
        #expect(Set(all).count == all.count)
        #expect(all.contains { $0.isLone })
        #expect(all.contains { !$0.isLone && $0 != current })
        let taken = all[1]
        let available = Action.dictate.suggestions(except: current) { $0 != taken }
        #expect(!available.contains(current))
        #expect(!available.contains(taken))
        #expect(!available.isEmpty)
        #expect(Action.dictate.suggestions(except: nil) { _ in false }.isEmpty)
    }

    @Test("Assistant offers only combinations, with its default first and conflicts removed")
    func assistantSuggestions() {
        let all = Shortcut.assistantSuggestions(except: nil) { _ in true }
        #expect(all.first == .assistantDefault)
        #expect(!all.contains { $0.isLone })
        let available = Shortcut.assistantSuggestions(except: .assistantDefault) { $0 != all.last }
        #expect(!available.isEmpty && !available.contains(.assistantDefault))
        #expect(available == Array(all.dropFirst().dropLast()))
        #expect(Shortcut.assistantSuggestions(except: nil) { _ in false }.isEmpty)
    }
}
