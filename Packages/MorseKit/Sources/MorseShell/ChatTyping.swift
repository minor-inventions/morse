import AppKit
import CoreText

extension Chat {
    public struct StepID: Equatable, Sendable {
        public let turn: String
        public let index: Int

        public init(turn: String, index: Int) {
            self.turn = turn
            self.index = index
        }
    }

    public struct Expansion: Equatable, Sendable {
        public private(set) var open: StepID?
        /// The segment ordinal identifies a request or correction, independent of step count.
        public private(set) var timeline: StepID?

        public func showsTimeline(_ id: StepID, steps: Range<Int>) -> Bool {
            if timeline == id { return true }
            guard let open, open.turn == id.turn else { return false }
            return steps.contains(open.index)
        }

        public mutating func toggleTimeline(_ id: StepID, steps: Range<Int>) {
            if showsTimeline(id, steps: steps) {
                if timeline == id { timeline = nil }
                if let open, open.turn == id.turn, steps.contains(open.index) { self.open = nil }
            } else {
                timeline = id
            }
        }

        public init(open: StepID? = nil) { self.open = open }

        /// A caption or another action can move the open step into a chip. Keep it
        /// open until its turn finishes, leaves the transcript, or the user folds it.
        public mutating func update(from old: [Turn], to turns: [Turn]) {
            if old.last?.id != turns.last?.id || old.last?.live != turns.last?.live
                || !turns.contains(where: { $0.id == timeline?.turn })
            {
                timeline = nil
            }
            guard let id = open else { return }
            let wasLive = old.last?.id == id.turn && old.last?.live == true
            guard let turn = turns.first(where: { $0.id == id.turn }),
                turn.fullTyping[id.index] != nil, !wasLive || turn.live
            else {
                open = nil
                return
            }
        }

        public mutating func toggle(_ id: StepID) {
            open = open == id ? nil : id
        }
    }

    /// Measure in the actual chat font. SwiftUI's tail truncation would lose the closing
    /// quote. Reserve space for both marks on the last visible line only when needed.
    public struct Typing: Equatable, Sendable {
        public let full: String
        public let preview: String
        public var cut: Bool { full != preview }

        public init(full: String, width: CGFloat, font: NSFont, lines: Int) {
            self.full = full
            let attributes: [NSAttributedString.Key: Any] = [.font: font]
            let words = NSAttributedString(string: full, attributes: attributes)
            let setter = CTTypesetterCreateWithAttributedString(words as CFAttributedString)
            var start = 0
            for line in 0..<lines {
                let end = start + CTTypesetterSuggestLineBreak(setter, start, width)
                if end >= words.length {
                    preview = full
                    return
                }
                if line == lines - 1 { break }
                start = end
            }
            let suffix = "…”"
            let space = max(1, width - ceil((suffix as NSString).size(withAttributes: attributes).width))
            let end = start + CTTypesetterSuggestLineBreak(setter, start, space)
            let prefix = full.prefix(upTo: String.Index(utf16Offset: end, in: full))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            preview = prefix + suffix
        }
    }
}
