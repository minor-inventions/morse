import Foundation
import Testing

@testable import MorseKeys

@Suite struct LoneKeyTests {
    @Test("Right ⌥ pressed and released alone is a press and a release")
    func alone() {
        var key = LoneKey(.rightOption)
        #expect(key.modifiers([.rightOption]) == .pressed)
        #expect(key.modifiers([]) == .released)
    }

    @Test("Typing a character with ⌥ held interrupts, and the release after is ignored")
    func chord() {
        var key = LoneKey(.rightOption)
        #expect(key.modifiers([.rightOption]) == .pressed)
        #expect(key.otherInput() == .interrupted)
        #expect(key.modifiers([]) == nil)
    }

    @Test("Adding another modifier interrupts (⌥⇧ is a chord, not right ⌥)")
    func secondModifier() {
        var key = LoneKey(.rightOption)
        key.modifiers([.rightOption])
        #expect(key.modifiers([.rightOption, .leftShift]) == .interrupted)
        #expect(key.modifiers([.rightOption]) == nil)
        #expect(key.modifiers([]) == nil)
    }

    @Test("Pressing right ⌥ while ⇧ is already held doesn't count, even after ⇧ is let go")
    func alreadyHeld() {
        var key = LoneKey(.rightOption)
        #expect(key.modifiers([.leftShift]) == nil)
        #expect(key.modifiers([.leftShift, .rightOption]) == nil)
        #expect(key.modifiers([.rightOption]) == nil)
        #expect(key.modifiers([]) == nil)
        #expect(key.modifiers([.rightOption]) == .pressed)
    }

    @Test("Left ⌥ isn't right ⌥")
    func otherSide() {
        var key = LoneKey(.rightOption)
        #expect(key.modifiers([.leftOption]) == nil)
        #expect(key.modifiers([]) == nil)
    }

    @Test("Keys typed while it isn't down don't matter")
    func otherInputIdle() {
        var key = LoneKey(.function)
        #expect(key.otherInput() == nil)
        #expect(key.modifiers([.function]) == .pressed)
    }
}

@Suite struct ShortcutTests {
    @Test(
        "Lone modifiers have names a person can read",
        arguments: [
            (ModifierKey.function, "🌐 Fn"), (.rightOption, "Right ⌥"), (.leftCommand, "Left ⌘"),
            (.rightShift, "Right ⇧"), (.leftControl, "Left ⌃"),
        ])
    func names(key: ModifierKey, name: String) {
        #expect(Shortcut.modifier(key).name == name)
    }

    @Test(
        "Modifier changes keep the side of each held key",
        arguments: [
            (UInt(0x0001), ModifierKey.leftControl), (0x2000, .rightControl), (0x0002, .leftShift),
            (0x0004, .rightShift), (0x0008, .leftCommand), (0x0010, .rightCommand),
            (0x0020, .leftOption), (0x0040, .rightOption), (0x0080_0000, .function),
        ])
    func held(flags: UInt, key: ModifierKey) {
        #expect(ModifierKey.held(in: .init(rawValue: flags)) == [key])
    }

    @Test("Holding both Option keys with Fn reports three keys. Releasing them leaves none.")
    func together() {
        #expect(ModifierKey.held(in: .init(rawValue: 0x0088_0060)) == [.leftOption, .rightOption, .function])
        #expect(ModifierKey.held(in: [.option, .capsLock]).isEmpty)
        #expect(ModifierKey.held(in: []).isEmpty)
    }

    @Test("A combination needs ⌃, ⌥ or ⌘, so plain or capital letters still type")
    func recordable() {
        #expect(Shortcut(key: 0, modifiers: []) == nil)
        #expect(Shortcut(key: 0, modifiers: .shift) == nil)
        #expect(Shortcut(key: 0, modifiers: .option) == .combo(key: 0, modifiers: .option))
        #expect(Shortcut(key: 2, modifiers: [.control, .shift]) != nil)
        #expect(Shortcut(key: 0, modifiers: .command) != nil)
    }

    @Test("Only lone modifiers are lone")
    func lone() {
        #expect(Shortcut.modifier(.rightOption).isLone)
        #expect(!Shortcut.optionSpace.isLone)
    }
}

@Suite struct KeyBindingsTests {
    let defaults = UserDefaults(suiteName: "morse-tests-\(UUID().uuidString)")!

    @Test("By default one key, ⌥Space, does both")
    func defaultDictate() {
        let keys = KeyBindings.load(from: defaults, key: "dictateKeys", default: .dictate)
        #expect(keys.one == .optionSpace)
        #expect(!keys.separate)
        #expect(keys.layout == .oneKey(lone: false))
        #expect(keys.active == [.main: .optionSpace])
    }

    @Test("Saved keys survive a restart")
    func roundTrip() {
        var keys = KeyBindings.dictate
        keys.separate = true
        keys.hold = .modifier(.rightOption)
        keys.tap = .combo(key: 2, modifiers: [.control, .shift])
        keys.save(to: defaults, key: "dictateKeys")
        #expect(KeyBindings.load(from: defaults, key: "dictateKeys", default: .dictate) == keys)
    }

    @Test("Two keys: hold and tap each get their own")
    func twoKeys() {
        let keys = KeyBindings(one: .optionSpace, separate: true, hold: .optionSpace, tap: .modifier(.rightOption))
        #expect(keys.layout == .twoKeys(holdLone: false, tapLone: true))
        #expect(keys.active == [.hold: .optionSpace, .tap: .modifier(.rightOption)])
    }

    @Test("Two keys set to the same shortcut act as one key")
    func sameTwice() {
        let keys = KeyBindings(one: nil, separate: true, hold: .modifier(.function), tap: .modifier(.function))
        #expect(keys.layout == .oneKey(lone: true))
        #expect(keys.active == [.main: .modifier(.function)])
    }

    @Test("Only a lone modifier needs Accessibility to be heard; combinations are system hotkeys")
    func needsAccessibility() {
        #expect(!KeyBindings.dictate.needsAccessibility)
        #expect(KeyBindings(one: .modifier(.rightOption)).needsAccessibility)
        #expect(
            KeyBindings(one: .optionSpace, separate: true, hold: .optionSpace, tap: .modifier(.rightOption))
                .needsAccessibility)
        // Not the one key while two are in use.
        #expect(
            !KeyBindings(one: .modifier(.rightOption), separate: true, hold: .optionSpace, tap: nil).needsAccessibility)
    }

    @Test("The lone key that needs Accessibility, for the pill to name")
    func loneKey() {
        #expect(KeyBindings.dictate.loneKey == nil)
        #expect(KeyBindings(one: .modifier(.leftOption)).loneKey == .modifier(.leftOption))
        #expect(
            KeyBindings(one: .optionSpace, separate: true, hold: .optionSpace, tap: .modifier(.rightOption)).loneKey
                == .modifier(.rightOption))
    }

    @Test("A missing key just isn't active")
    func missing() {
        let keys = KeyBindings(one: .optionSpace, separate: true, hold: nil, tap: .modifier(.rightOption))
        #expect(keys.active == [.tap: .modifier(.rightOption)])
        #expect(KeyBindings(one: nil).active.isEmpty)
    }

    @Test("Anything unreadable on disk falls back to the default")
    func corrupt() {
        defaults.set(Data("nope".utf8), forKey: "dictateKeys")
        #expect(KeyBindings.load(from: defaults, key: "dictateKeys", default: .dictate) == .dictate)
    }

    @Test("Fn in use is flagged, so Settings can explain how to stop macOS using it")
    func usesFn() {
        #expect(!KeyBindings.dictate.usesFunctionKey)
        #expect(KeyBindings(one: .modifier(.function)).usesFunctionKey)
        #expect(!KeyBindings(one: .modifier(.function), separate: true, hold: .optionSpace).usesFunctionKey)
    }
}

@Suite("Telling the user a lone key can't be heard")
struct KeyAccessTests {
    @Test("At launch: says so if it's missing, nothing if it's there or not needed")
    func launch() {
        var watch = KeyAccess()
        #expect(watch.check(needed: true, allowed: false) == .lost)
        var fine = KeyAccess()
        #expect(fine.check(needed: true, allowed: true) == nil)
        var combo = KeyAccess()
        #expect(combo.check(needed: false, allowed: false) == nil)
    }

    @Test("Once said, not again every second, so dismissing it sticks")
    func once() {
        var watch = KeyAccess()
        _ = watch.check(needed: true, allowed: false)
        #expect(watch.check(needed: true, allowed: false) == nil)
    }

    @Test("Allowed later: the problem can go; taken away later: says so again")
    func changes() {
        var watch = KeyAccess()
        _ = watch.check(needed: true, allowed: false)
        #expect(watch.check(needed: true, allowed: true) == .granted)
        #expect(watch.check(needed: true, allowed: true) == nil)
        #expect(watch.check(needed: true, allowed: false) == .lost)
    }

    @Test("Switching to a combination clears it; new keys are checked afresh")
    func keysChange() {
        var watch = KeyAccess()
        _ = watch.check(needed: true, allowed: false)
        #expect(watch.check(needed: false, allowed: false) == .granted)
        watch.reset()
        #expect(watch.check(needed: true, allowed: false) == .lost)
    }
}
