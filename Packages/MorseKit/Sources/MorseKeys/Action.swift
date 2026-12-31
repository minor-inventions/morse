import Foundation

/// What a key starts: dictation, with its own keys and `Trigger`.
public enum Action: String, CaseIterable, Codable, Sendable {
    case dictate

    public func suggestions(except current: Shortcut?, allowed: (Shortcut) -> Bool) -> [Shortcut] {
        let choices: [Shortcut] = [
            .optionSpace, .modifier(.rightOption), .combo(key: 49, modifiers: [.control, .option]),
            .modifier(.function),
        ]
        return choices.filter { $0 != current && allowed($0) }
    }
}

extension Shortcut {
    public static let searchDefault = Shortcut.combo(key: 49, modifiers: [.control, .shift])

    /// The Assistant's key was saved here, so one someone chose, or turned off, carries over.
    private static let searchKey = "controlShortcut"

    /// The key that opens the search window. Nil is off.
    public static func savedSearch(in defaults: UserDefaults) -> Shortcut? {
        KeyBindings.load(from: defaults, key: searchKey, default: KeyBindings(one: searchDefault)).one
    }

    public static func saveSearch(_ key: Shortcut?, in defaults: UserDefaults) {
        KeyBindings(one: key).save(to: defaults, key: searchKey)
    }

    /// Whether someone picked the key or turned it off, rather than leaving the default.
    public static func choseSearch(in defaults: UserDefaults) -> Bool { defaults.data(forKey: searchKey) != nil }
}

extension KeyBindings {
    /// A shortcut saved in the other layout may now belong to another action.
    /// Check only the keys about to be registered and leave the previous layout intact.
    public func changingLayout(separate: Bool, allowed: (Shortcut) -> Bool) -> Self {
        func checked(_ key: Shortcut?) -> Shortcut? { key.flatMap { allowed($0) ? $0 : nil } }

        var updated = self
        updated.separate = separate
        if separate {
            updated.hold = checked(hold ?? one)
            updated.tap = checked(tap)
        } else {
            updated.one = checked(one)
        }
        return updated
    }
}
