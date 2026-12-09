import Foundation

/// What a short turn in a conversation says about the conversation itself
/// (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md): "thanks" or "that's
/// all" ends it with no reply, and "mm-hmm" alone is the user listening, not a question.
public enum Closers {
    public enum Kind: Sendable, Equatable {
        /// Ends the conversation; Morse says nothing.
        case closer
        /// Only listening noises: not a turn.
        case backchannel
    }

    /// Phrases that end a conversation, alone or at the end of a short turn ("okay, thanks").
    static let closers = [
        "thanks", "thank you", "thanks a lot", "thank you very much", "cheers", "that's all", "that's it",
        "that is all", "never mind", "nevermind", "goodbye", "bye", "good bye", "we're done", "i'm done",
        "all good", "stop",
    ]
    /// Said only while listening; a turn of nothing but these is not a question. "Yes" and
    /// "sure" aren't here: they may answer something Morse asked.
    static let backchannels: Set<String> = [
        "mm-hmm", "mhm", "mm", "hmm", "uh-huh", "uh huh", "okay", "ok", "right", "cool", "got it", "i see", "nice",
        "great", "alright", "all right", "oh", "ah", "huh",
    ]
    /// A closer may end a turn this long at most; longer, it's part of a question.
    static let longest = 4
    /// Words that turn a closer around ("don't stop", "not that's it").
    static let negations: Set<String> = ["don't", "not", "dont", "keep", "can't", "cannot"]

    /// What `text` (one transcribed turn) is, or nil for a turn to answer.
    public static func kind(_ text: String) -> Kind? {
        var words = Self.words(text)
        // Said to Morse by name: "thanks, Morse".
        while words.count > 1, words.last == "morse" { words.removeLast() }
        guard !words.isEmpty else { return .backchannel }
        if isBackchannel(words) { return .backchannel }
        let phrase = words.joined(separator: " ")
        if closers.contains(phrase) { return .closer }
        guard words.count <= longest, !words.contains(where: negations.contains) else { return nil }
        for closer in closers where phrase.hasSuffix(" " + closer) {
            // What comes before is filler: "okay thanks", "great, that's all".
            let before = Self.words(String(phrase.dropLast(closer.count)))
            if before.allSatisfy({
                backchannels.contains($0) || ["morse", "please", "and", "so", "well", "no", "yeah", "yes"].contains($0)
            }) {
                return .closer
            }
        }
        return nil
    }

    /// A run of listening noises only: "mm-hmm", "okay okay", "yeah right".
    static func isBackchannel(_ words: [String]) -> Bool {
        var rest = words[...]
        while !rest.isEmpty {
            if rest.count >= 2, backchannels.contains(rest.prefix(2).joined(separator: " ")) {
                rest = rest.dropFirst(2)
            } else if let first = rest.first, backchannels.contains(first) {
                rest = rest.dropFirst()
            } else {
                return false
            }
        }
        return true
    }

    /// Lowercased words, punctuation off the ends ("Thanks!" → "thanks"), curly apostrophes straight.
    public static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: { $0.isWhitespace || $0 == "," })
            .map { $0.trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: "'-"))) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'-")) }
            .filter { !$0.isEmpty }
    }
}
