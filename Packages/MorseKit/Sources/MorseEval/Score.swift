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

    /// `wordErrors`, split into the code words and everything else, so a release that
    /// writes `AppModel.swift` worse shows apart from one that hears English worse. An extra
    /// word next to a code word ("get user by id" for getUserById) counts against the code word.
    public static func split(heard: String, expected: String, codeWords: [String]) -> WordSplit {
        let said = words(heard)
        let wanted = words(expected)
        let code = Set(codeWords.flatMap(words))
        let isCode = wanted.map(code.contains)
        // Levenshtein over words, the whole table, to walk back through the edits.
        var table = [Array(0...said.count)]
        for (i, want) in wanted.enumerated() {
            var row = [i + 1]
            for (j, got) in said.enumerated() {
                row.append(min(table[i][j] + (want == got ? 0 : 1), table[i][j + 1] + 1, row[j] + 1))
            }
            table.append(row)
        }
        var split = WordSplit(
            plain: WordErrors(errors: 0, words: isCode.filter { !$0 }.count),
            code: WordErrors(errors: 0, words: isCode.filter { $0 }.count))
        func charge(code: Bool) {
            if code { split.code.errors += 1 } else { split.plain.errors += 1 }
        }
        var (i, j) = (wanted.count, said.count)
        while i > 0 || j > 0 {
            if i > 0, j > 0, table[i][j] == table[i - 1][j - 1] + (wanted[i - 1] == said[j - 1] ? 0 : 1) {
                if wanted[i - 1] != said[j - 1] { charge(code: isCode[i - 1]) }
                (i, j) = (i - 1, j - 1)
            } else if i > 0, table[i][j] == table[i - 1][j] + 1 {
                charge(code: isCode[i - 1])
                i -= 1
            } else {
                // An extra word, between wanted[i - 1] and wanted[i].
                charge(code: [i - 1, i].contains { $0 >= 0 && $0 < isCode.count && isCode[$0] })
                j -= 1
            }
        }
        return split
    }

    /// How a code word went wrong, or nil if it's spelled exactly. Written wrong: every letter
    /// was heard, but spaces, dots or capitals are off ("app model.swift", "audio dot
    /// loudness"); the word list or rules can fix that. Misheard: the letters differ.
    public static func miss(_ codeWord: String, in heard: String) -> CodeWordMiss? {
        if containsWholeWord(heard, codeWord) { return nil }
        return letters(heard).contains(letters(codeWord)) ? .writtenWrong : .misheard
    }

    /// Lowercase letters and digits only, with spoken "dot", "dash" and "underscore" dropped.
    private static func letters(_ text: String) -> String {
        let spoken: Set<String> = ["dot", "dash", "underscore"]
        let kept = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .filter { !spoken.contains(String($0)) }
        return kept.joined()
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

public struct WordSplit: Sendable, Equatable {
    /// Every word that isn't part of a code word.
    public var plain: WordErrors
    /// The code words, with any extra words they were split into.
    public var code: WordErrors
}

public enum CodeWordMiss: Sendable, Equatable {
    case writtenWrong
    case misheard
}
