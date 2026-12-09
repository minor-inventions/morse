import MorseCore

/// Dictation or a question for the assistant, decided by how the request started and
/// where the text would land, never by how the sentence sounds
/// (docs/adr/0024-the-way-a-request-starts-decides-dictation-or-as.md).
///
/// Pure: no window, key or clock, so every rule is a test.
public enum Route: Sendable, Equatable {
    /// Paste `text`, as always.
    case dictate(String)
    /// Answer `question` out loud.
    case ask(String)

    /// How the request started.
    public enum Start: Sendable, Equatable {
        /// The dictation key (⌥Space): always dictation.
        case dictationKey
        /// The assistant key (⌥⇧Space): always the assistant.
        case assistantKey
        /// The wake word: "ask …" or "type …" first decides; otherwise where it would land.
        case wake
    }

    /// The word after the wake phrase that makes it a question, and the one that makes it
    /// dictation. Both are dropped from the text.
    public static let askWord = "ask"
    public static let typeWord = "type"

    /// `heard`: the transcript with the wake phrase already cut (`SpokenEdges`).
    /// `editableFocused`: a text field had focus when the request started; nil when Morse
    /// couldn't tell, which counts as a field (dictation sent to a model is the worse
    /// mistake). `assistantOn`: a model is picked; with none, everything is dictation.
    public static func decide(start: Start, heard: String, editableFocused: Bool?, assistantOn: Bool) -> Route {
        guard assistantOn else { return .dictate(heard) }
        switch start {
        case .dictationKey:
            return .dictate(heard)
        case .assistantKey:
            return .ask(dropping(askWord, from: heard) ?? heard)
        case .wake:
            if let question = dropping(askWord, from: heard) { return .ask(question) }
            if let text = dropping(typeWord, from: heard) { return .dictate(text) }
            // Nowhere to paste: reading a page, a PDF, Finder. A question, then.
            return editableFocused == false ? .ask(heard) : .dictate(heard)
        }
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

/// How a request started and where it would land, for `Route` to decide dictation or
/// assistant. Without one, `run` always dictates.
public struct Routing: Sendable, Equatable {
    public var start: Route.Start
    public var editableFocused: Bool?
    public var assistantOn: Bool

    public init(start: Route.Start, editableFocused: Bool?, assistantOn: Bool) {
        self.start = start
        self.editableFocused = editableFocused
        self.assistantOn = assistantOn
    }
}
