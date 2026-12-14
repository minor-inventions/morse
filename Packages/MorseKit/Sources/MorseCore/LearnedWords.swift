import Foundation

/// Fixes the user typed in the popover: "mor se" was heard, "Morse" was meant.
/// Kept in `learned.txt`, the same format as `words.txt`, and read on every
/// dictation. Only what the user typed and saved is ever written here.
public struct LearnedWords: WordSource {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// `~/Library/Application Support/Morse/learned.txt`.
    public static let standard = LearnedWords(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/learned.txt"))

    /// A missing or unreadable file is an empty list: dictation never fails over it.
    public func load() -> WordList {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return .empty }
        return WordList(parsing: text)
    }

    public enum Fix: Equatable, Sendable {
        case spelling(WordList.Entry)
        case overridden(String)
        case unchanged
        case invalid
    }

    /// The local spelling stage only. Capture it once while editing, then
    /// read both files again on Return, in case either changed.
    public struct Vocabulary: Sendable {
        public let learned: WordList
        public let words: WordList

        public var list: WordList { WordList.starter.adding(learned).adding(words) }

        public func fix(heard: String, written: String, replacing selection: String? = nil) -> Fix {
            let said = LearnedWords.said(heard)
            let written = written.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !said.isEmpty, !written.isEmpty, !written.contains(where: \.isNewline) else { return .invalid }
            if let override = words.entries.first(where: { $0.said == said }) {
                return .overridden(override.written)
            }
            let original = LearnedWords.phrase(heard)
            let current = list.revise(original)
            if current.text == written {
                // Undoing a later rule ("PR" → "p r") needs a spelling span
                // even when the spelling stage alone would leave the text intact.
                guard current.changes.isEmpty, let selection, LearnedWords.phrase(selection) != written else {
                    return .unchanged
                }
            }
            let entry = WordList.Entry(said: said, written: written)
            let proposed = list.adding(WordList(entries: [entry]))
            guard proposed.matches(entry, in: original) else { return .invalid }
            return .spelling(entry)
        }
    }

    public func vocabulary(words: any WordSource) -> Vocabulary {
        Vocabulary(learned: load(), words: words.load())
    }

    /// A literal spelling can be a real correction ("use state" instead of
    /// "useState"). Confirm the saved phrase through the same matcher.
    @discardableResult
    public func learn(
        heard: String, written: String, words: any WordSource = WordList.empty, replacing selection: String? = nil
    ) throws -> Fix {
        let before = vocabulary(words: words)
        let fix = before.fix(heard: heard, written: written, replacing: selection)
        guard case .spelling(let entry) = fix else { return fix }
        try WordFile(url: url).update { document in
            if document.text.isEmpty { document = WordDocument(parsing: Self.header) }
            try document.set(entry)
        }
        let after = vocabulary(words: words)
        guard after.learned.entries.contains(entry), after.list.matches(entry, in: Self.phrase(heard)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return fix
    }

    /// Removes the fix for `heard`, if there is one.
    public func forget(heard: String) throws {
        let said = Self.said(heard)
        try WordFile(url: url).update { $0.remove(said: said) }
    }

    private static func isWord(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_" || c == "'"
    }

    /// Keep case and internal separators for the actual replay.
    fileprivate static func phrase(_ heard: String) -> String {
        guard let start = heard.firstIndex(where: isWord), let end = heard.lastIndex(where: isWord) else { return "" }
        return String(heard[start...end])
    }

    /// "Mor se," → "mor se": the plain words a transcript is matched on.
    static func said(_ heard: String) -> String {
        heard.split(whereSeparator: { !isWord($0) })
            .joined(separator: " ").lowercased()
    }

    static let header = """
        # Words Morse learned from your fixes in the menu bar popover.
        # Same format as words.txt, which wins if both have the same words.

        """
}

/// The last dictation as words you can click in the popover.
public enum ClickedWords {
    /// Split on spaces, so each piece shows as it was pasted, punctuation and all.
    public static func split(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// The words from one click to another, in order, whichever was clicked first.
    public static func text(_ words: [String], from first: Int, to last: Int) -> String {
        let range = (min(first, last)..<max(first, last) + 1).clamped(to: words.indices)
        return words[range].joined(separator: " ")
    }
}

extension WordList {
    /// A literal result alone doesn't prove the matcher actually fired.
    fileprivate func matches(_ entry: Entry, in phrase: String) -> Bool {
        let revision = revise(phrase)
        return revision.text == entry.written
            && revision.changes == [Change(source: TextRules.spelling, range: 0..<entry.written.utf16.count)]
    }

    /// History holds the pasted text only. Offer a unique known spelling as
    /// an editable suggestion. When several phrases fit, ask for the words.
    public func correction(for selection: String) -> (said: String?, written: String) {
        // Keep symbols that belong to a spelling, e.g. “#expect,” or “.env”.
        var written = selection.trimmingCharacters(in: CharacterSet(charactersIn: "“”\""))
        var matches = entries.filter { $0.written == selection }
        if matches.isEmpty {
            while let last = written.last, ".,;:!?…".contains(last) { written.removeLast() }
            matches = entries.filter { $0.written == written }
        }
        guard let entry = matches.first else {
            let phrase = LearnedWords.phrase(selection)
            return (phrase, phrase)
        }
        return (matches.count == 1 ? entry.said : nil, entry.written)
    }
}
