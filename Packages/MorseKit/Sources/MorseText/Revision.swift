import MorseTextCore

/// What kind of place the text is going to. Rules only run where they make
/// sense: `prose` (and anything Morse doesn't know) leaves the text as said.
public enum Place: String, Sendable, CaseIterable {
    case terminal
    case codeEditor = "editor"
    /// The Claude and ChatGPT apps, where people talk to a model about code.
    case aiChat = "chat"
    case prose

    /// Places where code gets typed or talked about.
    public static let code: Set<Place> = [.terminal, .codeEditor, .aiChat]
}

/// One replacement in a text. Offsets are UTF-16, as `NSString` counts them.
public struct Edit: Sendable, Equatable {
    public var range: Range<Int>
    public var replacement: String

    public init(range: Range<Int>, replacement: String) {
        self.range = range
        self.replacement = replacement
    }
}

/// What wrote part of the text: `words` for the spelling stage, or a rule's id.
/// Holds no words, so it can be counted and logged.
public struct Change: Sendable, Equatable {
    public var source: String
    /// UTF-16 offsets in the text as it is now.
    public var range: Range<Int>

    public init(source: String, range: Range<Int>) {
        self.source = source
        self.range = range
    }
}

/// Text plus what each stage changed in it. Stages apply edits through it, so
/// the spans of earlier changes move with the text.
public struct Revision: Sendable, Equatable {
    public private(set) var text: String
    public private(set) var changes: [Change]

    public init(_ text: String, changes: [Change] = []) {
        self.text = text
        self.changes = changes
    }

    /// How many changes each source made.
    public var counts: [String: Int] {
        changes.reduce(into: [:]) { $0[$1.source, default: 0] += 1 }
    }

    /// Applies `edits` (ranges in the current text, not overlapping) as
    /// `source`, except where an edit would write inside a span from
    /// `protected` sources. Returns how many edits were applied.
    @discardableResult
    public mutating func apply(_ edits: [Edit], as source: String, protecting protected: Set<String> = []) -> Int {
        guard !edits.isEmpty else { return 0 }
        var spans: [UInt32] = []
        for change in changes {
            spans += [UInt32(change.range.lowerBound), UInt32(change.range.upperBound)]
            spans.append(protected.contains(change.source) ? 1 : 0)
        }
        var packed: [UInt8] = []
        for edit in edits {
            packed.add(edit.range.lowerBound)
            packed.add(edit.range.upperBound)
            packed.add(edit.replacement)
        }
        let room = text.utf8.count + packed.count + (changes.count + edits.count) * 8 + 16
        let made = Core.with(text) { bytes, size in
            Core.result("revise", room: room) {
                morse_text_revise(bytes, size, spans, spans.count, packed, packed.count, $0, $1)
            }
        }
        guard var made else { return 0 }
        text = made.string()
        for (index, range) in made.list({ $0.span() }).enumerated() { changes[index].range = range }
        let written = made.list { $0.span() }
        changes += written.map { Change(source: source, range: $0) }
        return written.count
    }
}
