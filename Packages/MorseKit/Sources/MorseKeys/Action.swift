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

/// The Mac's two recording-only hotkeys. A cleared key stays off across calls and launches.
public struct MeetingKeys: Codable, Equatable, Sendable {
    public var highlight: Shortcut? = .combo(key: 11, modifiers: [.control, .shift])
    public var quickNote: Shortcut? = .combo(key: 45, modifiers: [.control, .shift])

    private static let key = "meetingKeys"

    public static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    /// Settings may predate these defaults. Keep an existing assignment, even for dictation that's off.
    public func available(excluding taken: Set<Shortcut>) -> Self {
        func free(_ shortcut: Shortcut) -> Shortcut? {
            guard case .combo(let key, let modifiers) = shortcut, !taken.contains(shortcut) else { return nil }
            return Shortcut(key: key, modifiers: modifiers)
        }
        var result = self
        result.highlight = highlight.flatMap(free)
        result.quickNote = quickNote == highlight ? nil : quickNote.flatMap(free)
        return result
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
