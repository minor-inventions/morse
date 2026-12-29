import MorseModels

/// What the user wants done with what they said.
public enum Mode: Sendable, Equatable {
    /// Exactly what was said. Never leaves the Mac.
    case dictate
    /// What was said, lightly cleaned up by the user's chosen model.
    case clean
}

extension Mode {
    /// What the Cleanup switch in Settings means for the next dictation. `secret`: the
    /// text is going into a password field, or macOS had secure input on. That text is
    /// never sent to a cleanup provider, switch on or off (docs/security/threat-model.md).
    @MainActor public init(_ cleanup: CleanupSettings, secret: Bool = false) {
        self = Self.next(cleanupOn: cleanup.enabled, secret: secret)
    }

    public static func next(cleanupOn: Bool, secret: Bool) -> Mode {
        cleanupOn && !secret ? .clean : .dictate
    }
}
