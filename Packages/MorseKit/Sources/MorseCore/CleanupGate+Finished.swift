import Foundation

extension CleanupGate {
    /// The two things cleanup did that a skipped dictation still needs in a
    /// sentence place (prose, chat): a capital first letter and an ending.
    /// The speech model often writes "the build is green" for a whole sentence.
    /// A first word with a capital inside ("iPhone", "useEffect") is left alone.
    public static func finished(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespaces)
        guard let first = text.split(separator: " ").first else { return text }
        // Plain words only: not "github.com/foo", "iPhone" or "useEffect".
        if first.allSatisfy({ $0.isLetter && !$0.isUppercase || $0 == "'" }), let letter = first.first {
            text = letter.uppercased() + text.dropFirst()
        }
        if let last = text.last, last.isLetter || last.isNumber {
            text += questions.contains(first.lowercased()) ? "?" : "."
        }
        return text
    }

    /// First words of a question the speech model left unpunctuated.
    static let questions: Set<String> = [
        "what", "what's", "how", "why", "where", "when", "who", "which", "can", "could", "would", "should", "do",
        "does", "did", "is", "are", "will", "won't", "isn't", "aren't", "don't", "doesn't", "didn't",
    ]
}
