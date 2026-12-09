import MorseCore

/// Whether a transcript stops where a sentence can't: on "and", "um", "to", "the", "between".
/// The words after them haven't been said yet, however finished the voice sounds. A second
/// check beside Smart Turn, which hears only the sound, on the transcript made in the same
/// pause (docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md).
///
/// Pure, like `DictationEnd`.
public enum OpenEnd {
    /// Fillers, joining words, prepositions, articles and question words.
    static let words: Set<String> = [
        "um", "uh", "er", "erm", "hmm", "mm",
        "and", "or", "but", "so", "because", "cause", "if", "then", "than", "whether", "while",
        "the", "a", "an", "my", "your", "our", "their", "his", "its", "some", "every",
        "to", "of", "into", "onto", "between",
        "can", "could", "would", "should", "will",
        "how", "which", "why", "whose",
        "ask", "i", "we", "you're", "i'm", "it's", "there's", "what's",
    ]

    /// True when the last word leaves the sentence open. Empty text is open: nothing's been said.
    public static func open(_ text: String) -> Bool {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" })
        guard let last = words.last else { return true }
        return Self.words.contains(String(last).replacingOccurrences(of: "’", with: "'"))
    }
}
