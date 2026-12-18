import Foundation
import MorseSpeech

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

    private struct Line: Hashable, Sendable {
        let text: String
        let said: String?
        /// The line ending as it was in the file ("\n", "\r\n"), or "" for a last line without one.
        var end: String
    }

    private var lines: [Line] = []

    public init(parsing text: String) {
        // Split the way `WordList(parsing:)` does, keeping each line ending.
        var line = ""
        func finish(_ end: String) {
            lines.append(Line(text: line, said: WordList.Entry(line: line)?.said, end: end))
            line = ""
        }
        for character in text {
            if character.isNewline { finish(String(character)) } else { line.append(character) }
        }
        if !line.isEmpty { finish("") }
    }

    /// The file's text.
    public var text: String {
        lines.map { $0.text + $0.end }.joined()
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

        if let index = lines.firstIndex(where: { $0.said == old }) {
            let end = lines[index].end
            remove(said: old)
            lines.insert(Line(text: entry.line, said: entry.said, end: end), at: index)
        } else {
            let end = lines.first(where: { !$0.end.isEmpty })?.end ?? "\n"
            if let last = lines.indices.last, lines[last].end.isEmpty { lines[last].end = end }
            lines.append(Line(text: entry.line, said: entry.said, end: end))
        }
    }

    /// Removes every line for the word said as `said`.
    public mutating func remove(said: String) {
        let said = WordList.Entry.normalized(said)
        lines.removeAll { $0.said == said }
    }

    private func contains(_ said: String) -> Bool {
        lines.contains { $0.said == said }
    }
}

extension WordFile {
    /// Reads the file, applies `change` and writes it back, so edits made
    /// elsewhere since the last read aren't lost. A file that's there but
    /// can't be read throws instead of being overwritten.
    public func update(_ change: (inout WordDocument) throws -> Void) throws {
        let before = try read()
        var document = before
        try change(&document)
        guard document != before else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try document.text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read() throws -> WordDocument {
        guard FileManager.default.fileExists(atPath: url.path) else { return WordDocument(parsing: "") }
        return WordDocument(parsing: try String(contentsOf: url, encoding: .utf8))
    }
}
