import Foundation

/// A word file opened for editing, as Settings does. Words can be added,
/// changed and removed; comments and lines that aren't words are kept exactly
/// as they were, and so is every word line that wasn't changed.
public struct WordDocument: Hashable, Sendable {
    /// A word that wouldn't read back the same once written to the file.
    public struct Invalid: Error, Hashable {
        public let entry: WordList.Entry
    }

    private enum Line: Hashable, Sendable {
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

    private var lines: [Line]

    public init(parsing text: String) {
        lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            WordList.Entry(line: line).map { .entry($0, text: String(line)) } ?? .other(String(line))
        }
    }

    /// The words, in file order, as dictation reads them: where a word is
    /// listed twice, the later one wins.
    public var entries: [WordList.Entry] {
        WordList(entries: lines.compactMap(\.entry)).entries
    }

    /// The file's text.
    public var text: String {
        lines.map(\.text).joined(separator: "\n")
    }

    /// Adds `entry`, or changes the word said as `replacing` (or as `entry.said`)
    /// into it, in place. Any other lines for the same word are removed so the
    /// file says it once.
    public mutating func set(_ entry: WordList.Entry, replacing said: String? = nil) throws {
        guard !entry.said.contains("→"), !entry.written.contains(where: \.isNewline),
            WordList.Entry(line: entry.line) == entry
        else {
            throw Invalid(entry: entry)
        }
        let old = said.map { WordList.Entry(said: $0, written: "-").said } ?? entry.said
        let replaced = [old, entry.said]
        let line = Line.entry(entry, text: entry.line)
        if let index = lines.firstIndex(where: { $0.entry.map { replaced.contains($0.said) } == true }) {
            lines[index] = line
            lines = lines.enumerated().filter { offset, line in
                offset == index || line.entry.map { replaced.contains($0.said) } != true
            }.map(\.element)
        } else if lines.last == .other("") {
            lines.insert(line, at: lines.count - 1)
        } else if lines == [.other("")] || lines.isEmpty {
            lines = [line, .other("")]
        } else {
            lines.append(line)
        }
    }

    /// Removes every line for the word said as `said`.
    public mutating func remove(said: String) {
        let said = WordList.Entry(said: said, written: "-").said
        lines.removeAll { $0.entry?.said == said }
    }
}

extension WordFile {
    /// `~/Library/Application Support/Morse/learned.txt`: fixes Morse saved
    /// when you corrected a word. Same format as `words.txt`.
    public static let learned = WordFile(
        url: URL.applicationSupportDirectory.appendingPathComponent("Morse/learned.txt"))

    /// The file opened for editing. A missing or unreadable file is empty.
    public func document() -> WordDocument {
        WordDocument(parsing: (try? String(contentsOf: url, encoding: .utf8)) ?? "")
    }

    /// Reads the file, applies `change` and writes it back, so edits made
    /// elsewhere since the last read aren't lost.
    @discardableResult
    public func update(_ change: (inout WordDocument) throws -> Void) throws -> WordDocument {
        var document = document()
        try change(&document)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try document.text.write(to: url, atomically: true, encoding: .utf8)
        return document
    }
}
