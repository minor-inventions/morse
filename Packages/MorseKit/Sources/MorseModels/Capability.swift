import CoreGraphics

/// Something the assistant can do in a turn, as one module
/// (docs/adr/0038-the-brain-picks-what-to-do-inside-a-turn-from-a.md): marks, the board, the
/// canvas. Each brings its section of the system prompt, its channel (the inline tags it reads,
/// or later a tool), and when it's available. The turn's registry (`Capabilities`) builds the
/// prompt from the available ones, in a fixed order, and the brain decides which to use. The
/// rest of a module (how its tags are read and played) lives with its stage, in `MorseAgent`.
public protocol Capability: Sendable {
    /// "marks", "board", "canvas". Logs and tests use it; it's never spoken.
    var id: String { get }
    /// How the brain uses it.
    var channel: CapabilityChannel { get }
    /// Whether this turn may use it, from what code knows (`TurnFacts`), never from the brain.
    func isAvailable(_ facts: TurnFacts) -> Bool
    /// Its section of the system prompt.
    func prompt(_ facts: TurnFacts) -> String
    /// Answers that use it can run long (a page), so the brain gets more room.
    var longAnswers: Bool { get }
}

extension Capability {
    public var longAnswers: Bool { false }
}

/// How the brain uses a capability (ADR 0038, decision 2).
public enum CapabilityChannel: Sendable, Equatable {
    /// Show: inline tags in the spoken answer, `[[name …]]`, played with the sentence they're
    /// in. The tag names it reads.
    case tags([String])
    /// Do: a native tool call the brain makes, run by code (ADR 0038, decision 2; ADR 0043).
    case tool(ToolSpec)
}

/// A tool as the brain is told about it: a name, what it does, and its typed arguments.
/// Adapters turn it into their provider's tool format. Holds no user data.
public struct ToolSpec: Sendable, Equatable {
    public var name: String
    public var description: String
    public var parameters: [Parameter]

    public struct Parameter: Sendable, Equatable {
        public enum Kind: String, Sendable { case string, number }
        public var name: String
        public var kind: Kind
        public var description: String
        public var required: Bool

        public init(_ name: String, _ kind: Kind, _ description: String, required: Bool = true) {
            self.name = name
            self.kind = kind
            self.description = description
            self.required = required
        }
    }

    public init(name: String, description: String, parameters: [Parameter]) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }

    /// The arguments as JSON Schema, which both providers take.
    public var schema: [String: Any] {
        var properties: [String: Any] = [:]
        for parameter in parameters {
            properties[parameter.name] = ["type": parameter.kind.rawValue, "description": parameter.description]
        }
        return [
            "type": "object", "properties": properties,
            "required": parameters.filter(\.required).map(\.name), "additionalProperties": false,
        ]
    }
}

/// What code knows for sure about a turn, from the Mac and the settings (ADR 0038, decision 1).
public struct TurnFacts: Sendable, Equatable {
    /// The brain is a cloud provider, not a server on this Mac.
    public var cloud: Bool
    /// Morse looked at the front window, and its description goes with the question.
    public var screen: Bool
    /// The canvas's page area.
    public var page: CGSize
    /// The brain may act (ADR 0038 call 2, ADR 0043): its adapter calls tools, and it passed the
    /// must-not-act evals or the hidden switch is on (`ActionGate`). Off, no Do capability is
    /// offered and no tool is sent.
    public var actions: Bool

    public init(cloud: Bool, screen: Bool = false, page: CGSize = AssistantPrompt.page, actions: Bool = false) {
        self.cloud = cloud
        self.screen = screen
        self.page = page
        self.actions = actions
    }
}

/// The capabilities a turn may offer, in the order their sections go in the prompt, and the
/// facts about the brain that don't change with the question. Always-on sections come first,
/// so a provider's or local server's prompt cache reuses the longest prefix (ADR 0038, 0040).
public struct Capabilities: Sendable, Equatable {
    /// Every registered capability, in prompt order.
    public let registered: [any Capability]
    /// The brain is a cloud provider.
    public var cloud: Bool
    /// The brain may act (`TurnFacts.actions`).
    public var actions: Bool

    /// None: a question with only the core prompt (tests and benches that need nothing else).
    public init(_ registered: [any Capability] = [], cloud: Bool = false, actions: Bool = false) {
        self.registered = registered
        self.cloud = cloud
        self.actions = actions
    }

    /// The tools this turn sends, in registry order.
    public func tools(_ facts: TurnFacts) -> [ToolSpec] {
        available(facts).compactMap { if case .tool(let spec) = $0.channel { spec } else { nil } }
    }

    /// The ones this turn may use, in prompt order.
    public func available(_ facts: TurnFacts) -> [any Capability] {
        registered.filter { $0.isAvailable(facts) }
    }

    /// Whether `id` is registered and available.
    public func offers(_ id: String, _ facts: TurnFacts) -> Bool {
        available(facts).contains { $0.id == id }
    }

    public static func == (lhs: Capabilities, rhs: Capabilities) -> Bool {
        lhs.cloud == rhs.cloud && lhs.actions == rhs.actions && lhs.registered.map(\.id) == rhs.registered.map(\.id)
    }
}
