import Foundation
import MorseTextCore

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

    public private(set) var text: String

    public init(parsing text: String) {
        self.text = text
    }

    public mutating func add(_ entry: WordList.Entry) throws {
        try edit(.add, entry)
    }

    public mutating func set(_ entry: WordList.Entry, replacing said: String? = nil) throws {
        try edit(.set, entry, replacing: said.map(WordList.Entry.normalized) ?? "")
    }

    public mutating func remove(said: String) throws {
        let entry = WordList.Entry(said: said, written: "")
        guard !entry.said.isEmpty else { return }
        try edit(.remove, entry)
    }

    private enum Operation: UInt64 { case add, set, remove }

    private mutating func edit(_ operation: Operation, _ entry: WordList.Entry, replacing old: String = "") throws {
        let result = Core.with(text) { raw, size in
            Core.with(entry.said) { said, phraseSize in
                Core.with(entry.written) { written, spellingSize in
                    Core.with(old) { previous, previousSize in
                        Core.result("word_edit", room: size + phraseSize + spellingSize + 32) {
                            morse_text_word_edit(
                                operation.rawValue, raw, size, said, phraseSize, written, spellingSize,
                                previous, previousSize, $0, $1)
                        }
                    }
                }
            }
        }
        guard var result else { throw CocoaError(.fileWriteUnknown) }
        switch result.number() {
        case 0: text = result.string()
        case 1: throw Invalid(entry: entry)
        case 2: throw Taken(said: result.string())
        default: throw CocoaError(.fileWriteUnknown)
        }
    }
}
