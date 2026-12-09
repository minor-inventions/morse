import Foundation

/// A new picture Morse draws on a board of its own while it talks
/// (docs/adr/0036-morse-draws-new-pictures-on-a-board-of-its-own-f.md). The brain fills in a
/// small catalog with inline tags in the answer it already streams, one piece just before the
/// sentence that explains it: `[[board flow "How a fridge stays cold"]] [[node c "Compressor"]]
/// A pump called the compressor…`. Morse lays the picture out and draws it.
public enum Visual {
    /// The four kinds of picture.
    public enum Kind: String, Sendable, Equatable, CaseIterable {
        /// Boxes joined by arrows: how things connect or happen in order.
        case flow
        /// Events along a line.
        case timeline
        /// A table: options across the top, one row per point.
        case compare
        /// Bars for a few numbers.
        case chart
    }

    /// One tag as written, before it's checked against the board it goes on.
    public enum Tag: Sendable, Equatable {
        case board(Kind, title: String, unit: String?)
        case node(id: String, label: String)
        case edge(from: String, to: String, label: String?)
        case event(when: String, what: String)
        case columns([String])
        case row(label: String, cells: [String])
        case bar(label: String, value: Double)
        /// Puts the ink back on a box already drawn.
        case focus(id: String)
        /// Opens the canvas: a page the brain writes in HTML, for strong cloud brains
        /// (`Page`). The page follows in a code block.
        case canvas(title: String)
        /// Lights up the page's parts marked `data-step="n"`.
        case step(Int)

        /// The tag names, so the mark parser knows these aren't broken marks.
        public static let names: Set<String> = [
            "board", "node", "edge", "event", "columns", "row", "bar", "focus", "canvas", "step",
        ]

        /// A tag for the canvas, not the board.
        public var isCanvas: Bool {
            switch self {
            case .canvas, .step: true
            default: false
            }
        }

        /// `[[…]]`'s inside, or nil when it isn't a board tag or is malformed. Lenient as marks
        /// are (curly quotes, `node: a`, a `$` or `%` or `,` in a number), strict otherwise.
        public init?(parsing body: String) {
            let tokens = Mark.tokens(body)
            guard let first = tokens.first, !first.quoted else { return nil }
            let name = first.text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard Self.names.contains(name) else { return nil }
            let rest = tokens.dropFirst()
            let quoted = rest.filter(\.quoted).map { Self.clean($0.text) }
            let bare = rest.filter { !$0.quoted }.map(\.text)
            guard !quoted.contains(where: \.isEmpty) else { return nil }
            switch name {
            case "board":
                guard bare.count == 1, let kind = Kind(rawValue: bare[0].lowercased()), quoted.count <= 2 else {
                    return nil
                }
                self = .board(kind, title: quoted.first ?? "", unit: quoted.dropFirst().first)
            case "node":
                guard bare.count == 1, quoted.count == 1 else { return nil }
                self = .node(id: bare[0], label: quoted[0])
            case "edge":
                guard bare.count == 2, quoted.count <= 1 else { return nil }
                self = .edge(from: bare[0], to: bare[1], label: quoted.first)
            case "event":
                // `[[event "1957" "Sputnik"]]`, or the year bare: `[[event 1957 "Sputnik"]]`.
                if quoted.count == 2, bare.isEmpty {
                    self = .event(when: quoted[0], what: quoted[1])
                } else if quoted.count == 1, bare.count == 1 {
                    self = .event(when: bare[0], what: quoted[0])
                } else {
                    return nil
                }
            case "columns":
                guard bare.isEmpty, (2...Visual.mostColumns).contains(quoted.count) else { return nil }
                self = .columns(quoted)
            case "row":
                guard bare.isEmpty, quoted.count >= 2 else { return nil }
                self = .row(label: quoted[0], cells: Array(quoted.dropFirst()))
            case "bar":
                // The number bare, or quoted as models sometimes do.
                let words = bare + quoted.dropFirst()
                guard quoted.count >= 1, words.count == 1, let value = Self.number(words[0]) else { return nil }
                self = .bar(label: quoted[0], value: value)
            case "canvas":
                guard bare.isEmpty, quoted.count == 1 else { return nil }
                self = .canvas(title: quoted[0])
            case "step":
                guard quoted.isEmpty, bare.count == 1, let n = Int(bare[0]), (1...99).contains(n) else { return nil }
                self = .step(n)
            default:  // focus
                guard bare.count == 1, quoted.isEmpty else { return nil }
                self = .focus(id: bare[0])
            }
        }

        /// One line, and short: the longest a label on the board may be.
        static func clean(_ text: String) -> String {
            let one = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return one.count > Visual.longestLabel ? String(one.prefix(Visual.longestLabel - 1)) + "…" : one
        }

        /// `12.5`, `1,200`, `$4`, `18%`: a finite number of zero or more.
        static func number(_ word: String) -> Double? {
            let digits = word.filter { !"$,%€£".contains($0) }
            guard let value = Double(digits), value.isFinite, value >= 0 else { return nil }
            return value
        }
    }

    /// A piece that made it onto the board, checked: what the layout places.
    public enum Piece: Sendable, Equatable {
        case node(id: String, label: String)
        case edge(from: String, to: String, label: String?)
        case event(when: String, what: String)
        case columns([String])
        case row(label: String, cells: [String])
        case bar(label: String, value: Double)
        case focus(id: String)

        /// Something new to see (focus only moves the ink).
        public var visible: Bool {
            if case .focus = self { false } else { true }
        }
    }

    /// What one sentence adds to the board, with what the board is.
    public struct Step: Sendable, Equatable {
        public var kind: Kind
        public var title: String
        public var unit: String?
        public var pieces: [Piece]
        /// A new board in a follow-up: it replaces the one that's up (ADR 0040).
        public var fresh: Bool

        public init(kind: Kind, title: String, unit: String? = nil, pieces: [Piece], fresh: Bool = false) {
            self.kind = kind
            self.title = title
            self.unit = unit
            self.pieces = pieces
            self.fresh = fresh
        }
    }

    /// The most boxes, events, rows or bars on one board: as many as fit with no text
    /// under `BoardStyle.smallestText`.
    public static func most(_ kind: Kind) -> Int {
        switch kind {
        case .flow, .chart: 8
        case .timeline, .compare: 6
        }
    }
    /// The most options a table compares.
    public static let mostColumns = 4
    /// The longest label kept.
    public static let longestLabel = 48

    /// Reads one answer's board tags sentence by sentence, keeps what fits the board and drops
    /// the rest, counted: a second board, pieces before the board or of the wrong kind, an
    /// edge to a box never drawn, a row before the columns, more than `most(kind)`.
    ///
    /// In a conversation (ADR 0040) the next answer goes on with the last one's builder
    /// (`carried()`): pieces add to the board that's up, with the same ids, and a new
    /// `[[board]]` replaces it once.
    public struct Builder: Sendable, Equatable {
        public private(set) var kind: Kind?
        public private(set) var title = ""
        public private(set) var unit: String?
        /// Tags that couldn't be used, for the logs.
        public private(set) var dropped = 0
        /// Pieces that made it.
        public private(set) var kept = 0
        private var boxes = Set<String>()
        private var columns = 0
        private var count = 0
        /// From an earlier answer: its own `[[board]]` may still replace this board.
        private var carriedOver = false
        /// This sentence opened a board over a carried one.
        private var replaced = false

        public init() {}

        /// This board, for the next answer of the same conversation.
        public func carried() -> Builder {
            var next = self
            next.carriedOver = true
            next.dropped = 0
            next.kept = 0
            return next
        }

        /// What one sentence's tags add, or nil when they add nothing. Boxes come before
        /// arrows, so an arrow may name a box written after it in the same sentence.
        public mutating func add(_ tags: [Tag]) -> Step? {
            replaced = false
            let pieces = pieces(tags)
            guard let kind, !pieces.isEmpty else { return nil }
            return Step(kind: kind, title: title, unit: unit, pieces: pieces, fresh: replaced)
        }

        mutating func pieces(_ tags: [Tag]) -> [Piece] {
            var pieces: [Piece] = []
            let ordered =
                tags.filter { if case .edge = $0 { false } else { true } }
                + tags.filter {
                    if case .edge = $0 { true } else { false }
                }
            for tag in ordered {
                if case .board = tag, carriedOver {
                    // A follow-up draws a new picture: the old one goes as this one comes.
                    let (dropped, kept) = (dropped, kept)
                    self = Builder()
                    (self.dropped, self.kept) = (dropped, kept)
                    replaced = true
                    pieces.removeAll()
                    open(tag)
                } else if case .board = tag, kind == nil {
                    open(tag)
                } else if let piece = take(tag) {
                    pieces.append(piece)
                    kept += 1
                } else {
                    dropped += 1
                }
            }
            return pieces
        }

        private mutating func open(_ tag: Tag) {
            guard case .board(let kind, let title, let unit) = tag else { return }
            self.kind = kind
            self.title = title
            self.unit = unit
        }

        private mutating func take(_ tag: Tag) -> Piece? {
            guard let kind else { return nil }
            let full = count >= Visual.most(kind)
            switch (tag, kind) {
            case (.node(let id, let label), .flow):
                if boxes.contains(id) { return .focus(id: id) }
                guard !full else { return nil }
                boxes.insert(id)
                count += 1
                return .node(id: id, label: label)
            case (.edge(let from, let to, let label), .flow):
                guard from != to, boxes.contains(from), boxes.contains(to) else { return nil }
                return .edge(from: from, to: to, label: label)
            case (.focus(let id), .flow):
                return boxes.contains(id) ? .focus(id: id) : nil
            case (.event(let when, let what), .timeline):
                guard !full else { return nil }
                count += 1
                return .event(when: when, what: what)
            case (.columns(let names), .compare):
                guard columns == 0 else { return nil }
                columns = names.count
                return .columns(names)
            case (.row(let label, var cells), .compare):
                // Rows with no columns first make a table without a header.
                if columns == 0 { columns = min(cells.count, Visual.mostColumns) }
                guard !full else { return nil }
                cells = Array(cells.prefix(columns))
                while cells.count < columns { cells.append("") }
                count += 1
                return .row(label: label, cells: cells)
            case (.bar(let label, let value), .chart):
                guard !full else { return nil }
                count += 1
                return .bar(label: label, value: value)
            default:
                return nil
            }
        }
    }
}
