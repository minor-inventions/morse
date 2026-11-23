import Foundation

public struct WordErrors: Sendable, Equatable {
    /// Words wrong, missing or extra.
    public var errors: Int
    /// Words in the expected text.
    public var words: Int

    public init(errors: Int, words: Int) {
        self.errors = errors
        self.words = words
    }
}

/// How close a transcript came to the expected text.
public enum Score {
    /// The code words not spelled exactly right, as whole words, case and all.
    /// "UseEffect" or "use effect" don't count for `useEffect`.
    public static func missingCodeWords(in heard: String, codeWords: [String]) -> [String] {
        codeWords.filter { !containsWholeWord(heard, $0) }
    }

    /// Word-level edit distance, ignoring case and punctuation at word ends.
    /// Word accuracy is 1 - errors / words.
    public static func wordErrors(heard: String, expected: String) -> WordErrors {
        let said = words(heard)
        let wanted = words(expected)
        // Levenshtein over words, one row at a time.
        var previous = Array(0...said.count)
        for (i, want) in wanted.enumerated() {
            var row = [i + 1]
            for (j, got) in said.enumerated() {
                row.append(min(previous[j] + (want == got ? 0 : 1), previous[j + 1] + 1, row[j] + 1))
            }
            previous = row
        }
        return WordErrors(errors: previous[said.count], words: wanted.count)
    }

    private static func words(_ text: String) -> [String] {
        let ends = CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "@#_"))
        return text.lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: ends) }
            .filter { !$0.isEmpty }
    }

    private static func containsWholeWord(_ text: String, _ word: String) -> Bool {
        var searchFrom = text.startIndex
        while let found = text.range(of: word, range: searchFrom..<text.endIndex) {
            let before = found.lowerBound == text.startIndex ? nil : text[text.index(before: found.lowerBound)]
            let after = found.upperBound == text.endIndex ? nil : text[found.upperBound]
            if !isWordCharacter(before) && !isWordCharacter(after) { return true }
            searchFrom = text.index(after: found.lowerBound)
        }
        return false
    }

    private static func isWordCharacter(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character.isLetter || character.isNumber || character == "_"
    }
}
