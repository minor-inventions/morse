import Foundation

/// A word file opened for editing, as Settings does. Words can be added,
/// changed and removed; comments and lines that aren't words are kept exactly
/// as they were, and so is every word line that wasn't changed.
public struct WordDocument: Hashable, Sendable {
    /// A word that wouldn't read back the same once written to the file.
    public struct Invalid: Error, Hashable {
        public let entry: WordList.Entry
    }

    /// The word is already in the list, so adding or renaming onto it would
    /// lose how it's written now.
    public struct Taken: Error, Hashable {
        public let said: String
    }

    private enum Content: Hashable, Sendable {
        case entry(WordList.Entry, text: String)
        case other(String)

        var entry: WordList.Entry? {
            if case .entry(let entry, _) = self { entry } else { nil }
        }

        var text: String {
            switch self {
            case .entry(_, let text), .other(let text): text
            }
        }
    }

    private struct Line: Hashable, Sendable {
        var content: Content
        /// The line ending as it was in the file ("\n", "\r\n"), or "" for a last line without one.
        var end: String
    }

    private var lines: [Line] = []

    public init(parsing text: String) {
        // Split the way `WordList(parsing:)` does, keeping each line ending.
        var line = ""
        func finish(_ end: String) {
            let content = WordList.Entry(line: line).map { Content.entry($0, text: line) } ?? .other(line)
            lines.append(Line(content: content, end: end))
            line = ""
        }
        for character in text {
            if character.isNewline { finish(String(character)) } else { line.append(character) }
        }
        if !line.isEmpty { finish("") }
    }

    /// The words, in file order, as dictation reads them: where a word is
    /// listed twice, the later one wins.
    public var entries: [WordList.Entry] {
        WordList(entries: lines.compactMap(\.content.entry)).entries
    }

    /// The file's text.
    public var text: String {
        lines.map { $0.content.text + $0.end }.joined()
    }

    /// Adds a new word. Throws `Taken` if it's already in the list.
    public mutating func add(_ entry: WordList.Entry) throws {
        guard !contains(entry.said) else { throw Taken(said: entry.said) }
        try set(entry)
    }

    /// Adds `entry`, or changes the word said as `replacing` (or as `entry.said`)
    /// into it, in place. Other lines for the same word are removed so the file
    /// says it once. Renaming onto a different word that's already listed throws `Taken`.
    public mutating func set(_ entry: WordList.Entry, replacing said: String? = nil) throws {
        guard !entry.said.contains("→"), !entry.written.contains(where: \.isNewline),
            WordList.Entry(line: entry.line) == entry
        else {
            throw Invalid(entry: entry)
        }
        let old = said.map(WordList.Entry.normalized) ?? entry.said
        if old != entry.said, contains(entry.said) { throw Taken(said: entry.said) }

        let content = Content.entry(entry, text: entry.line)
        if let index = lines.firstIndex(where: { $0.content.entry?.said == old }) {
            lines[index].content = content
            lines = lines.enumerated().filter { offset, line in
                offset == index || line.content.entry?.said != old
            }.map(\.element)
        } else {
            let end = lines.first(where: { !$0.end.isEmpty })?.end ?? "\n"
            if let last = lines.indices.last, lines[last].end.isEmpty { lines[last].end = end }
            lines.append(Line(content: content, end: end))
        }
    }

    /// Removes every line for the word said as `said`.
    public mutating func remove(said: String) {
        let said = WordList.Entry.normalized(said)
        lines.removeAll { $0.content.entry?.said == said }
    }

    private func contains(_ said: String) -> Bool {
        lines.contains { $0.content.entry?.said == said }
    }
}

extension WordFile {
    /// `~/Library/Application Support/Morse/learned.txt`: fixes Morse saves
    /// when you correct a word (#8). Same format as `words.txt`.
    public static let learned = WordFile(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/learned.txt"))

    /// The file opened for editing. A missing or unreadable file is empty.
    public func document() -> WordDocument {
        (try? read()) ?? WordDocument(parsing: "")
    }

    /// Reads the file, applies `change` and writes it back, so edits made
    /// elsewhere since the last read aren't lost. A file that's there but
    /// can't be read throws instead of being overwritten.
    @discardableResult
    public func update(_ change: (inout WordDocument) throws -> Void) throws -> WordDocument {
        let before = try read()
        var document = before
        try change(&document)
        guard document != before else { return document }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try document.text.write(to: url, atomically: true, encoding: .utf8)
        return document
    }

    private func read() throws -> WordDocument {
        guard FileManager.default.fileExists(atPath: url.path) else { return WordDocument(parsing: "") }
        return WordDocument(parsing: try String(contentsOf: url, encoding: .utf8))
    }
}
