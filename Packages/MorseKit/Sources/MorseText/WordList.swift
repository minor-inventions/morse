import Foundation
import MorseTextCore

/// Words Morse should spell the way you write them: "use effect" → `useEffect`.
///
/// Lists come from several places (the starter list, your own file, and later
/// fixes Morse learns and your project's names) and are combined with `adding`.
/// A list is plain text, one entry per line:
///
///     # Comments start with "# ".
///     use effect -> useEffect
///     app model dot swift → AppModel.swift
public struct WordList: Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        /// How it's said, in plain lowercase words: "use effect", "dot swift", "g h".
        public let said: String
        /// How it's written: "useEffect", ".swift", "gh".
        public let written: String

        public init(said: String, written: String) {
            self.said = Self.normalized(said)
            self.written = written
        }

        /// How a said phrase is compared: lowercase, single spaces.
        public static func normalized(_ said: String) -> String {
            said.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        }

        /// One line of the plain-text format, or nil for comments, blanks and
        /// anything else that isn't an entry.
        public init?(line: some StringProtocol) {
            guard let entry = WordList.read(String(line)).first else { return nil }
            self = entry
        }

        /// The entry as a line of the plain-text format.
        public var line: String { "\(said) -> \(written)" }
    }

    public private(set) var entries: [Entry]

    public static let empty = WordList(entries: [])

    public init(entries: [Entry]) {
        // Later entries win when two lists say the same thing.
        var seen = Set<String>()
        self.entries = entries.reversed().filter { seen.insert($0.said).inserted }.reversed()
    }

    /// Reads the plain-text format. Lines that aren't entries are skipped.
    public init(parsing text: String) {
        self.init(entries: Self.read(text))
    }

    /// Temporary hints for a single dictation, parsed by the same rules as Omarchy.
    public static func window(_ text: String) -> WordList {
        WordList(entries: read(text, source: .window))
    }

    package func windowSpellings(for text: String) -> WordList {
        guard !entries.isEmpty else { return .empty }
        return Core.with(text) { morse_text_allow_window_spelling($0, $1) == 1 } ? self : .empty
    }

    package static func previousWindow(_ text: String) -> WordList {
        WordList(entries: read(text, source: .previous))
    }

    package static func expandedWindow(_ text: String) -> WordList {
        WordList(entries: read(text, source: .expanded))
    }

    package func guesses(in text: String) -> WordList {
        WordList(entries: Self.read(text, source: .guesses(entries.map(\.line).joined(separator: "\n"))))
    }

    private enum Source { case dictionary, window, previous, expanded, guesses(String) }

    private static func read(_ text: String, source: Source = .dictionary) -> [Entry] {
        var made = Core.with(text) { bytes, size in
            Core.result("words", room: size * 2 + 64) { out, room in
                switch source {
                case .dictionary: morse_text_read_words(bytes, size, out, room)
                case .window: morse_text_window_words(bytes, size, out, room)
                case .expanded: morse_text_expanded_window_words(bytes, size, out, room)
                case .previous: morse_text_previous_window_words(bytes, size, out, room)
                case .guesses(let hints):
                    Core.with(hints) { terms, count in
                        morse_text_window_misses(bytes, size, terms, count, out, room)
                    }
                }
            }
        }
        return made?.list { result in
            let said = result.string()
            return Entry(said: said, written: result.string())
        } ?? []
    }

    /// This list with `other`'s entries added. `other` wins where both say the same thing.
    public func adding(_ other: WordList) -> WordList {
        if entries.isEmpty { return other }
        if other.entries.isEmpty { return self }
        return WordList(entries: entries + other.entries)
    }

    /// Replaces said words in a transcript with how they're written. Matches
    /// whole words, ignoring case, and allows for how the speech model writes
    /// spoken spelling: "y m. l." for "y m l", "model. swift" for "model dot swift".
    public func spell(_ text: String) -> String {
        revise(text).text
    }

    /// `spell`, with a change (source `words`) for each span a list entry
    /// wrote. Rules never edit inside those spans, so the user's words win.
    public func revise(_ text: String) -> Revision {
        guard !entries.isEmpty, !text.isEmpty else { return Revision(text) }
        var packed: [UInt8] = []
        packed.reserveCapacity(entries.count * 48)
        for entry in entries {
            packed.add(entry.said)
            packed.add(entry.written)
        }
        let made = Core.with(text) { bytes, size in
            Core.result("spell", room: size * 2 + 256) {
                morse_text_spell(bytes, size, packed, packed.count, $0, $1)
            }
        }
        guard var made else { return Revision(text) }
        let spelled = made.string()
        return Revision(spelled, changes: made.list { Change(source: TextRules.spelling, range: $0.span()) })
    }
}
