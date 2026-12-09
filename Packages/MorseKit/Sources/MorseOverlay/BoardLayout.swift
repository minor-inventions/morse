import AppKit

/// Where each piece of the board goes, worked out as sentences arrive and never changed
/// after: a new piece only widens the view (ADR 0036). In board points, top-left origin.
///
/// - Flow: boxes in layers left to right, a box one layer after the box its arrow comes
///   from, four layers to a row, then wrapping to a row below. Boxes sharing a layer stack
///   above and below the middle line.
/// - Timeline: events along a line, labels alternating below and above.
/// - Compare: a table growing down, the options across the top.
/// - Chart: bars left to right, rescaled together as bigger numbers arrive.
public struct BoardLayout: Sendable {
    public enum Item: Sendable, Equatable {
        case box(id: String, rect: CGRect, label: String)
        case arrow(from: CGRect, to: CGRect, label: String?, back: Bool)
        case event(at: CGPoint, when: String, what: String, below: Bool)
        case cell(rect: CGRect, text: String, header: Bool, rule: Bool)
        case bar(index: Int, label: String, value: Double)
        case focus(id: String)
    }

    public struct Placed: Sendable, Equatable {
        public var item: Item
        /// Which step brought it: the board's nth sentence with pieces.
        public var step: Int
        /// Its place among that step's pieces, for the stagger.
        public var order: Int
    }

    public let kind: Visual.Kind
    public let title: String
    public let unit: String?
    public private(set) var items: [Placed] = []
    /// Steps added so far.
    public private(set) var steps = 0
    private(set) var boxes: [String: CGRect] = [:]
    private var rank: [String: Int] = [:]
    private var slots: [Int: Int] = [:]
    private var lastRank = -1
    private var events = 0
    private var bars = 0
    private var columns = 0
    private var rowY: CGFloat = 0

    static let layers = 4
    static let layerWidth: CGFloat = 196
    static let slotHeight: CGFloat = 92
    static let rowGap: CGFloat = 230
    static let eventGap: CGFloat = 140
    static let labelColumn: CGFloat = 150
    static let barGap: CGFloat = 96
    static let barHeight: CGFloat = 240

    public init(kind: Visual.Kind, title: String, unit: String? = nil) {
        self.kind = kind
        self.title = title
        self.unit = unit
    }

    /// One sentence's pieces, as the next step.
    public mutating func add(_ pieces: [Visual.Piece]) {
        let step = steps
        steps += 1
        var order = 0
        let edges = pieces.compactMap { piece -> (String, String)? in
            if case .edge(let a, let b, _) = piece { (a, b) } else { nil }
        }
        func place(_ item: Item) {
            items.append(Placed(item: item, step: step, order: order))
            order += 1
        }
        for piece in pieces {
            switch piece {
            case .node(let id, let label):
                // After the box an arrow comes from, or before the one it goes to.
                let before = edges.filter { $0.1 == id }.compactMap { rank[$0.0] }
                let after = edges.filter { $0.0 == id }.compactMap { rank[$0.1] }
                let layer = before.max().map { $0 + 1 } ?? after.min().map { max($0 - 1, 0) } ?? lastRank + 1
                rank[id] = layer
                lastRank = max(lastRank, layer)
                let slot = slots[layer, default: 0]
                slots[layer] = slot + 1
                // 0, below, above, further below…
                let offset = slot == 0 ? 0 : (slot % 2 == 1 ? (slot + 1) / 2 : -(slot / 2))
                let size = Self.boxSize(label)
                let center = CGPoint(
                    x: CGFloat(layer % Self.layers) * Self.layerWidth,
                    y: CGFloat(layer / Self.layers) * Self.rowGap + CGFloat(offset) * Self.slotHeight)
                let rect = CGRect(
                    x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
                boxes[id] = rect
                place(.box(id: id, rect: rect, label: label))
            case .edge(let a, let b, let label):
                guard let from = boxes[a], let to = boxes[b], let ra = rank[a], let rb = rank[b] else { continue }
                // Back along the same row: loops over the top.
                let back = rb <= ra && rb / Self.layers == ra / Self.layers
                place(.arrow(from: from, to: to, label: label, back: back))
            case .focus(let id):
                items.append(Placed(item: .focus(id: id), step: step, order: order))
            case .event(let when, let what):
                place(
                    .event(
                        at: CGPoint(x: CGFloat(events) * Self.eventGap, y: 0), when: when, what: what,
                        below: events % 2 == 0))
                events += 1
            case .columns(let names):
                columns = names.count
                let width = Self.cellWidth(columns)
                for (index, name) in names.enumerated() {
                    let rect = CGRect(x: Self.labelColumn + CGFloat(index) * width, y: 0, width: width, height: 40)
                    items.append(
                        Placed(
                            item: .cell(rect: rect, text: name, header: true, rule: index == 0), step: step,
                            order: order))
                }
                rowY = 40
                order += 1
            case .row(let label, let cells):
                if columns == 0 { columns = cells.count }
                let width = Self.cellWidth(columns)
                let height = max(
                    44,
                    ([Self.textHeight(label, width: Self.labelColumn - 16, size: 15)]
                        + cells.map { Self.textHeight($0, width: width - 16, size: 15) }).max()! + 18)
                items.append(
                    Placed(
                        item: .cell(
                            rect: CGRect(x: 0, y: rowY, width: Self.labelColumn, height: height), text: label,
                            header: true, rule: true), step: step, order: order))
                for (index, cell) in cells.enumerated() {
                    let rect = CGRect(
                        x: Self.labelColumn + CGFloat(index) * width, y: rowY, width: width, height: height)
                    items.append(
                        Placed(
                            item: .cell(rect: rect, text: cell, header: false, rule: false), step: step, order: order))
                }
                rowY += height
                order += 1
            case .bar(let label, let value):
                place(.bar(index: bars, label: label, value: value))
                bars += 1
            }
        }
    }

    /// The table's full width, for its rules.
    var tableWidth: CGFloat { Self.labelColumn + CGFloat(max(columns, 1)) * Self.cellWidth(columns) }

    static func cellWidth(_ count: Int) -> CGFloat {
        let room = BoardStyle.morse.size.width - 2 * BoardStyle.pad - labelColumn
        return max(110, min(200, room / CGFloat(max(count, 1))))
    }

    static func textHeight(_ text: String, width: CGFloat, size: CGFloat) -> CGFloat {
        let words = NSAttributedString(string: text, attributes: [.font: BoardStyle.font(size)])
        return ceil(
            words.boundingRect(with: CGSize(width: width, height: 400), options: [.usesLineFragmentOrigin]).height)
    }

    static func boxSize(_ label: String) -> CGSize {
        let words = NSAttributedString(string: label, attributes: [.font: BoardStyle.font(16, .semibold)])
        let width = min(max(words.size().width + 32, 104), 168)
        let height = textHeight(label, width: width - 24, size: 16) + 24
        return CGSize(width: width, height: max(height, 46))
    }

    /// What's drawn by step `step`, in board points: the view fits this. Tables keep room
    /// for five rows and timelines for five events from the start, so what's drawn stays put.
    public func bounds(through step: Int) -> CGRect {
        var area = CGRect.null
        var count = 0
        for placed in items where placed.step <= step {
            switch placed.item {
            case .box(_, let rect, _): area = area.union(rect)
            case .arrow(let a, let b, _, let back):
                area = area.union(a).union(b)
                if back { area = area.union(a.offsetBy(dx: 0, dy: -70)) }
                // Back up a row: runs out to the box's left.
                if b.maxY < a.minY { area = area.union(a.insetBy(dx: -BoardPieces.detour - 4, dy: 0)) }
            case .event(let at, _, _, _): area = area.union(CGRect(x: at.x - 70, y: at.y - 74, width: 140, height: 148))
            case .cell(let rect, _, _, _): area = area.union(rect)
            case .bar: count += 1
            case .focus: break
            }
        }
        switch kind {
        case .chart:
            return CGRect(x: 0, y: -28, width: max(CGFloat(count), 3) * Self.barGap, height: Self.barHeight + 28 + 34)
        case .compare where !area.isNull:
            area = area.union(CGRect(x: 0, y: 0, width: area.width, height: 40 + 5 * 44))
        case .timeline where !area.isNull:
            area = area.union(CGRect(x: -70, y: -74, width: 4 * Self.eventGap + 140, height: 148))
        default: break
        }
        if area.isNull { return CGRect(x: -50, y: -30, width: 100, height: 60) }
        return area.insetBy(dx: -12, dy: -12)
    }
}
