import Foundation

/// What a key starts: dictation, with its own keys and `Trigger`.
public enum Action: String, CaseIterable, Codable, Sendable {
    case dictate

    /// Use the same conflict check for the menu and for a recorded shortcut.
    public func suggestions(except current: Shortcut?, allowed: (Shortcut) -> Bool) -> [Shortcut] {
        let choices: [Shortcut] = [
            .optionSpace, .modifier(.rightOption), .combo(key: 49, modifiers: [.control, .option]),
            .modifier(.function),
        ]
        return choices.filter { $0 != current && allowed($0) }
    }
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
