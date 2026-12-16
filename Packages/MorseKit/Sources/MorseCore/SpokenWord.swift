import Foundation

/// Words as heard, compared without case or punctuation.
public enum SpokenWord {
    /// Letters and digits only, lowercased: "Morse," → "morse".
    public static func bare(_ word: String) -> String {
        String(word.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
