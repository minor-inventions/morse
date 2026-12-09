import Foundation

/// What a key starts: dictation, or a question for the assistant. Each has its own keys and
/// its own `Trigger` (docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md).
public enum Action: String, CaseIterable, Codable, Sendable {
    case dictate
    case ask

    /// The other one: pressing its key while this one listens switches the take.
    public var other: Action { self == .dictate ? .ask : .dictate }
}

extension KeyBindings {
    /// The assistant's keys out of the box: ⌥⇧Space, held or tapped.
    public static let ask = KeyBindings(one: .askKey)

    /// The assistant's keys for someone who has never set them: ⌥⇧Space, or none when their
    /// dictation keys already use it, so an update never takes a key away from dictation.
    public static func askDefault(dictation: KeyBindings) -> KeyBindings {
        dictation.shortcuts.contains(.askKey) ? KeyBindings(one: nil) : .ask
    }

    /// Every shortcut set for this action, in use or kept for the other layout.
    public var shortcuts: Set<Shortcut> {
        Set([one, hold, tap].compactMap(\.self))
    }
}

/// Why a new shortcut can't be used.
public enum KeyClash: Equatable, Sendable {
    /// The other action already uses it.
    case other(Action)
    /// macOS uses it for one of its own shortcuts.
    case system

    /// Checks `shortcut`, about to be set for `action`. `keys`: what each action has now.
    /// `system`: macOS's enabled shortcuts. The same shortcut for this action's hold and tap
    /// keys is fine: two keys set alike act as one.
    public static func check(
        _ shortcut: Shortcut, for action: Action, keys: [Action: KeyBindings], system: Set<Shortcut>
    ) -> KeyClash? {
        if keys[action.other]?.active.values.contains(shortcut) == true { return .other(action.other) }
        if system.contains(shortcut) { return .system }
        return nil
    }
}

extension KeyBindings {
    /// These keys without any of `taken`: when two actions end up sharing a shortcut (one of
    /// them switched layout after the check), the first keeps it and nothing fires twice.
    public func without(_ taken: some Collection<Shortcut>) -> KeyBindings {
        var keys = self
        if let one, taken.contains(one) { keys.one = nil }
        if let hold, taken.contains(hold) { keys.hold = nil }
        if let tap, taken.contains(tap) { keys.tap = nil }
        return keys
    }
}
