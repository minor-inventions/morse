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

    /// Saves a fix. `heard` is the words as they were pasted ("Mor se,"); only
    /// the words count, so punctuation and capitals are dropped. A fix for the
    /// same words replaces the old one. Nothing is saved if either side is
    /// empty, or the fix is no change.
    public func learn(heard: String, written: String) throws {
        let said = Self.said(heard)
        let written = written.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !written.isEmpty, !written.contains("\n"),
            written != heard.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return }
        let others = load().entries.filter { $0.said != said }
        try save(others + [WordList.Entry(said: said, written: written)])
    }

    /// Removes the fix for `heard`, if there is one.
    public func forget(heard: String) throws {
        let said = Self.said(heard)
        let entries = load().entries
        let kept = entries.filter { $0.said != said }
        guard kept.count != entries.count else { return }
        try save(kept)
    }

    /// "Mor se," → "mor se": the plain words a transcript is matched on.
    static func said(_ heard: String) -> String {
        heard.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == "'") })
            .joined(separator: " ").lowercased()
    }

    private func save(_ entries: [WordList.Entry]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lines = entries.map { "\($0.said) -> \($0.written)\n" }.joined()
        try (Self.header + lines).write(to: url, atomically: true, encoding: .utf8)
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
