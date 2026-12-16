import Foundation

/// Words as heard, compared without case or punctuation.
public enum SpokenWord {
    /// The word that ends a hands-free take when it's said on its own and a pause follows.
    public static let done = "done"

    /// Letters and digits only, lowercased: "Morse," → "morse".
    public static func bare(_ word: String) -> String {
        String(word.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
