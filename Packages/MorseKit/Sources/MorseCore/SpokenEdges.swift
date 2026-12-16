import Foundation

/// What a hands-free take cuts off its own text: "done" at the end when the take ended on
/// it (decision 3).
public struct SpokenEdges: Sendable, Equatable {
    /// Cut when it's the last word: "done", for a dictation that "done" and a pause ended.
    /// Nil after the key or the pill ended it: the user said "done" on purpose then.
    public var endWord: String?

    public init(endWord: String? = nil) {
        self.endWord = endWord?.lowercased()
    }

    /// The word that ends a hands-free dictation when it's followed by a pause.
    public static let done = "done"

    /// `text` with the edges cut, or exactly as it was when there's nothing to cut.
    public func apply(to text: String) -> String {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let endWord, let last = words.last, Self.bare(last) == endWord else { return text }
        let closing = last.last(where: { ".!?".contains($0) })
        words.removeLast()

        var result = words.joined(separator: " ")
        // "Send it to Bob, done." → "Send it to Bob."
        while let last = result.last, ",;:-–—".contains(last) { result.removeLast() }
        let ends = result.last.map { ".!?".contains($0) } ?? true
        if !ends, let closing { result.append(closing) }
        return result
    }

    /// Letters and digits only, lowercased: "Morse," → "morse".
    public static func bare(_ word: String) -> String {
        String(word.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
