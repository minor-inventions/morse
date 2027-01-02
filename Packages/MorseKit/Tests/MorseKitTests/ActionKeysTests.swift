import Foundation
import Testing

@testable import MorseKeys

/// Dictation's keys: switching layouts and the suggestions the recorder offers.
@Suite struct ActionKeysTests {
    static let controlSpace = Shortcut.combo(key: 49, modifiers: .control)
    static let rightCommand = Shortcut.modifier(.rightCommand)

    @Test("Meeting shortcuts start on ⌃⇧B and ⌃⇧N and remember a change or a cleared key")
    func meetingShortcuts() throws {
        let name = "ActionKeysTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var keys = MeetingKeys.load(from: defaults)
        #expect(keys.highlight == .combo(key: 11, modifiers: [.control, .shift]))
        #expect(keys.quickNote == .combo(key: 45, modifiers: [.control, .shift]))
        keys.highlight = Self.controlSpace
        keys.quickNote = nil
        keys.save(to: defaults)
        #expect(MeetingKeys.load(from: defaults) == keys)
    }

    @Test("Meeting shortcuts never take over an existing key, including on upgrade")
    func meetingConflicts() throws {
        var keys = MeetingKeys()
        let b = try #require(keys.highlight)
        let n = try #require(keys.quickNote)
        let available = keys.available(excluding: [b])
        #expect(available.highlight == nil && available.quickNote == n)
        #expect(keys.available(excluding: [n]).quickNote == nil)
        keys.quickNote = b
        #expect(keys.available(excluding: []).quickNote == nil)
        keys.highlight = Self.rightCommand
        #expect(keys.available(excluding: []).highlight == nil)
    }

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

    @Test("Search takes over the Assistant's key: the default, one someone chose, or off")
    func searchKeySurvivesAnUpgrade() throws {
        let name = "ActionKeysTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(Shortcut.savedSearch(in: defaults) == .searchDefault && !Shortcut.choseSearch(in: defaults))
        // As the Assistant saved it.
        KeyBindings(one: Self.controlSpace).save(to: defaults, key: "controlShortcut")
        #expect(Shortcut.savedSearch(in: defaults) == Self.controlSpace)
        KeyBindings(one: nil).save(to: defaults, key: "controlShortcut")
        #expect(Shortcut.savedSearch(in: defaults) == nil && Shortcut.choseSearch(in: defaults))
        Shortcut.saveSearch(.searchDefault, in: defaults)
        #expect(Shortcut.savedSearch(in: defaults) == .searchDefault)
    }
}
