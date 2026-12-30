import Foundation

/// How the Insights page sits in a window measured in tape cells:
/// a spread, one roomy column, or one narrow column. Every width is in cells.
public struct InsightsLayout: Equatable, Sendable {
    /// Narrower than this, the key: value block and the apps go below.
    public static let roomy = 84
    /// From this many columns the page is a spread: this week on a left page `side` cells
    /// wide, a hairline `gutter` cells from each, and every week's tape on the right.
    public static let spread = 120
    public static let side = 46
    public static let gutter = 3
    /// The printout's widest: the spread with the longest tape (7 dashes of 10 cells and the
    /// companion). A wider window leaves the room on the right, as other pages do.
    public static let measure = 152
    /// A tape line's label and total, before its marks.
    public static let label = 19
    /// The apps table.
    public static let apps = 24
    /// The companion after this week's marks: 2 cells on, 3 wide (`TapeScale.page`).
    public static let companion = 5

    /// The page's width, at most `measure`.
    public let columns: Int
    public let isSpread: Bool
    public let isRoomy: Bool
    /// The tape's own width: the right page in a spread, else the whole column.
    public let pane: Int
    /// Too narrow for a week's label and its shortest marks on one row: each week prints its
    /// label and total on a row of their own, its marks on the row under them from the margin.
    public let stacksTape: Bool
    /// The most cells a tape line may take (`Tape(widest:)`): the room it really has, never
    /// less than the shortest line every week can be drawn in.
    public let tapeWidest: Int

    public init(columns: Int) {
        let columns = min(columns, Self.measure)
        self.columns = columns
        isSpread = columns >= Self.spread
        isRoomy = columns >= Self.roomy
        pane = isSpread ? columns - Self.side - 2 * Self.gutter : columns
        // A line ends a gap and the companion before the apps, or the page's edge.
        let beside = pane - Self.label - Self.companion - (isRoomy && !isSpread ? Self.apps + 2 : 0)
        stacksTape = beside < Tape.shortest
        tapeWidest = max(stacksTape ? pane - Self.companion : beside, Tape.shortest)
    }

    /// A piece of a printed line. After another piece on its row it starts `gap` cells on,
    /// `joiner` printed first (" · "), and never before `column`: the key: value block's
    /// columns. A piece that starts a row drops its joiner and starts at the row's indent.
    public struct Piece: Equatable, Sendable {
        public let text: String
        public let column: Int
        public let gap: Int
        public let joiner: String

        public init(_ text: String, column: Int = 0, gap: Int = 0, joiner: String = "") {
            self.text = text
            self.column = column
            self.gap = gap
            self.joiner = joiner
        }
    }

    /// Part of one piece on one row, `start` cells in, with its joiner when it follows another:
    /// at its piece's column (`anchored`), else `gap` cells after the run before.
    public struct Run: Equatable, Sendable {
        public let piece: Int
        public let text: String
        public let start: Double
        public var anchored = false
        public var gap = 0
    }

    /// `pieces` laid along rows `width` cells wide, each after the one before. A piece that
    /// doesn't fit goes on to the next row whole, `indent` cells in; one too long for any row
    /// breaks at its spaces. Nothing is shortened: only a single word wider than a row runs
    /// past it. Measure complete runs in tape cells so proportional glyphs and kerning count.
    public static func flow(
        _ pieces: [Piece], width: Int, indent: Int = 0,
        measure: (Int, String) -> Double = { _, text in Double(text.count) }
    ) -> [[Run]] {
        let width = Double(width)
        var rows: [[Run]] = [[]]
        var end = 0.0
        func newRow() {
            rows.append([])
            end = Double(indent)
        }
        func place(_ run: Run) {
            rows[rows.count - 1].append(run)
            end = run.start + measure(run.piece, run.text)
        }
        for (index, piece) in pieces.enumerated() {
            func cells(_ text: String) -> Double { measure(index, text) }
            let words = piece.text.split(separator: " ").map(String.init)
            guard !words.isEmpty else { continue }
            func after() -> Double { max(Double(piece.column), end + Double(piece.gap)) }
            let whole = words.joined(separator: " ")
            if !rows[rows.count - 1].isEmpty, after() + cells(piece.joiner + whole) > width,
                Double(indent) + cells(whole) <= width
            {
                newRow()
            }
            for (n, word) in words.enumerated() {
                let row = rows[rows.count - 1]
                if row.isEmpty {
                    place(Run(piece: index, text: word, start: rows.count == 1 ? Double(piece.column) : end))
                } else if n == 0 {
                    if after() + cells(piece.joiner + word) > width {
                        newRow()
                        place(Run(piece: index, text: word, start: end))
                    } else {
                        let anchored = Double(piece.column) > end + Double(piece.gap)
                        place(
                            Run(
                                piece: index, text: piece.joiner + word, start: after(), anchored: anchored,
                                gap: anchored ? 0 : piece.gap))
                    }
                } else if let last = row.last, last.start + cells(last.text + " " + word) > width {
                    newRow()
                    place(Run(piece: index, text: word, start: end))
                } else if let last = row.last {
                    rows[rows.count - 1][row.count - 1] = Run(
                        piece: index, text: last.text + " " + word, start: last.start, anchored: last.anchored,
                        gap: last.gap)
                    end = last.start + cells(last.text + " " + word)
                }
            }
        }
        return rows.last?.isEmpty == true ? Array(rows.dropLast()) : rows
    }
}
