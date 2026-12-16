/// Something the assistant can do in a turn, as one module: today, marks. Each brings its
/// section of the system prompt, its channel (the inline tags it reads), and when it's
/// available. The turn's registry (`Capabilities`) builds the
/// prompt from the available ones, in a fixed order, and the brain decides which to use. The
/// rest of a module (how its tags are read and played) lives with its stage, in `MorseAgent`.
public protocol Capability: Sendable {
    /// "marks". Logs and tests use it; it's never spoken.
    var id: String { get }
    /// How the brain uses it.
    var channel: CapabilityChannel { get }
    /// Whether this turn may use it, from what code knows (`TurnFacts`), never from the brain.
    func isAvailable(_ facts: TurnFacts) -> Bool
    /// Its section of the system prompt.
    func prompt(_ facts: TurnFacts) -> String
}

/// How the brain uses a capability (decision 2).
public enum CapabilityChannel: Sendable, Equatable {
    /// Show: inline tags in the spoken answer, `[[name …]]`, played with the sentence they're
    /// in. The tag names it reads.
    case tags([String])
}

/// What code knows for sure about a turn, from the Mac and the settings (decision 1).
public struct TurnFacts: Sendable, Equatable {
    /// Morse looked at the front window, and its description goes with the question.
    public var screen: Bool

    public init(screen: Bool = false) {
        self.screen = screen
    }
}

/// The capabilities a turn may offer, in the order their sections go in the prompt.
/// Always-on sections come first, so a provider's or local server's prompt cache reuses the
/// longest prefix.
public struct Capabilities: Sendable, Equatable {
    /// Every registered capability, in prompt order.
    public let registered: [any Capability]

    /// None: a question with only the core prompt (tests and benches that need nothing else).
    public init(_ registered: [any Capability] = []) {
        self.registered = registered
    }

    /// The ones this turn may use, in prompt order.
    public func available(_ facts: TurnFacts) -> [any Capability] {
        registered.filter { $0.isAvailable(facts) }
    }

    public static func == (lhs: Capabilities, rhs: Capabilities) -> Bool {
        lhs.registered.map(\.id) == rhs.registered.map(\.id)
    }
}
