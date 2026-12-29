import Foundation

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

    /// The same edit with the characters that don't change trimmed off both
    /// ends: "localhost 3000" → "localhost:3000" only writes the ":".
    func trimmed(in text: NSString) -> Edit {
        let old = Array(text.substring(with: NSRange(range)).utf16)
        let new = Array(replacement.utf16)
        var start = 0
        while start < old.count, start < new.count, old[start] == new[start] { start += 1 }
        var end = 0
        while end < old.count - start, end < new.count - start, old[old.count - 1 - end] == new[new.count - 1 - end] {
            end += 1
        }
        // Don't split a surrogate pair or a composed character: fall back to the whole edit.
        let kept = String(utf16CodeUnits: Array(new[start..<(new.count - end)]), count: new.count - start - end)
        guard kept.utf16.count == new.count - start - end else { return self }
        return Edit(range: (range.lowerBound + start)..<(range.upperBound - end), replacement: kept)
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
        let current = text as NSString
        let guarded = changes.filter { protected.contains($0.source) }.map(\.range)
        let kept = edits.map { $0.trimmed(in: current) }
            .filter { edit in !guarded.contains { Self.touches(edit.range, $0) } }
            .sorted { $0.range.lowerBound < $1.range.lowerBound }
        guard !kept.isEmpty else { return 0 }

        let out = NSMutableString(string: text)
        for edit in kept.reversed() { out.replaceCharacters(in: NSRange(edit.range), with: edit.replacement) }
        text = out as String

        changes = changes.map { change in
            var change = change
            change.range = Self.moved(change.range, by: kept)
            return change
        }
        var shift = 0
        for edit in kept {
            let length = edit.replacement.utf16.count
            let start = edit.range.lowerBound + shift
            changes.append(Change(source: source, range: start..<(start + length)))
            shift += length - edit.range.count
        }
        return kept.count
    }

    /// Whether writing over `edit` would change something inside `span`.
    private static func touches(_ edit: Range<Int>, _ span: Range<Int>) -> Bool {
        if edit.isEmpty { return span.lowerBound < edit.lowerBound && edit.lowerBound < span.upperBound }
        return edit.overlaps(span)
    }

    /// Where `span` ends up after `edits`. A span an edit overlaps grows to cover it.
    private static func moved(_ span: Range<Int>, by edits: [Edit]) -> Range<Int> {
        var lower = span.lowerBound
        var upper = span.upperBound
        var shift = 0
        for edit in edits {
            let delta = edit.replacement.utf16.count - edit.range.count
            if edit.range.upperBound <= span.lowerBound {
                lower += delta
                upper += delta
            } else if edit.range.lowerBound >= span.upperBound {
                break
            } else {
                // Overlaps: cover the whole edit too.
                lower = min(lower, edit.range.lowerBound + shift)
                upper = max(upper + delta, edit.range.lowerBound + shift + edit.replacement.utf16.count)
            }
            shift += delta
        }
        return lower..<upper
    }
}
