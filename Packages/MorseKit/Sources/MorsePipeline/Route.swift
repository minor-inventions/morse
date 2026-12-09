import MorseCore

/// Dictation or a question for the assistant, decided only by how the request started:
/// never by what's focused or how the sentence sounds
/// (docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md, which replaced
/// ADR 0024's focus rule and "type …").
///
/// Pure: no window, key or clock, so every rule is a test.
public enum Route: Sendable, Equatable {
    /// Paste `text`, as always.
    case dictate(String)
    /// Answer `question` out loud.
    case ask(String)

    /// How the request started.
    public enum Start: Sendable, Equatable {
        /// The dictation key (⌥Space by default): always dictation.
        case dictationKey
        /// The assistant key (⌥⇧Space by default): always the assistant.
        case assistantKey
        /// The wake word: always the assistant.
        case wake

        /// Whether it starts a question.
        public var asks: Bool { self != .dictationKey }
    }

    /// A habit word before a question ("Hey Jarvis, ask …"): dropped, never needed.
    public static let askWord = "ask"

    /// `heard`: the transcript with the wake phrase already cut (`SpokenEdges`).
    public static func decide(start: Start, heard: String) -> Route {
        guard start.asks else { return .dictate(heard) }
        return .ask(dropping(askWord, from: heard) ?? heard)
    }

    /// `text` without `word` as its first word (any case, with its comma), and the next
    /// word capitalized; nil when `text` doesn't start with it.
    static func dropping(_ word: String, from text: String) -> String? {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first, SpokenEdges.bare(first) == word else { return nil }
        words.removeFirst()
        var rest = words.joined(separator: " ")
        if let initial = rest.first, initial.isLowercase { rest = initial.uppercased() + rest.dropFirst() }
        return rest
    }
}

/// How a request started, for `Route` to decide dictation or assistant. Without one, `run`
/// always dictates.
public struct Routing: Sendable, Equatable {
    public var start: Route.Start

    public init(start: Route.Start) {
        self.start = start
    }
}
