import MorseCore
import MorsePipeline

/// Dictation or a question for the assistant, decided only by how the request started:
/// never by what's focused or how the sentence sounds
/// (this replaced an earlier focus rule and "type …").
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

        /// Whether it starts a question.
        public var asks: Bool { self != .dictationKey }
    }

    /// `heard`: the transcript.
    public static func decide(start: Start, heard: String) -> Route {
        start.asks ? .ask(heard) : .dictate(heard)
    }
}

/// How a request started, for `Route` to decide dictation or assistant. Given to dictation's
/// `Pipeline.run` as its `Handoff`, it claims a question for the assistant; without one, `run`
/// always dictates.
public struct Routing: Handoff, Equatable {
    public var start: Route.Start

    public init(start: Route.Start) {
        self.start = start
    }

    public func claim(_ heard: String) -> String? {
        guard case .ask(let question) = Route.decide(start: start, heard: heard) else { return nil }
        return question
    }
}
