import AppKit

/// Approach A's renderer: Morse lays the board out itself, piece by piece as sentences
/// arrive, never moving what's drawn (a new piece only widens the view), and draws it in
/// the marks' language (docs/design/marks.md): ruled lines, the pill's near-black, one warm
/// ink for what's being said now. Posed at any time `t`, so the film can step frame by frame.
enum Look {
    static let panel = CGSize(width: 720, height: 420)
    static let pad: CGFloat = 28
    static let ink = NSColor(srgbRed: 0xF0 / 255, green: 0x54 / 255, blue: 0x29 / 255, alpha: 1)
    static let chalk = NSColor.white
    static let dim = NSColor(white: 1, alpha: 0.55)
    static let boxFill = NSColor(white: 0.17, alpha: 1)
    static let panelFill = NSColor(white: 0.12, alpha: 0.94)
    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }
    /// ease-out, cubic-bezier(0.23, 1, 0.32, 1), close enough for a film.
    static func out(_ x: Double) -> Double { let x = min(max(x, 0), 1); return 1 - pow(1 - x, 4) }
    /// The drawer curve for the view widening, cubic-bezier(0.32, 0.72, 0, 1).
    static func drawer(_ x: Double) -> Double { let x = min(max(x, 0), 1); return 1 - pow(1 - x, 3) }
}

struct BoardLayout {
    enum Item {
        case box(id: String, rect: CGRect, label: String)
        case arrow(from: CGRect, to: CGRect, label: String?, back: Bool)
        case event(at: CGPoint, when: String, what: String, below: Bool)
        case cell(rect: CGRect, text: String, header: Bool, rule: Bool)
        case bar(index: Int, label: String, value: Double)
        case focus(id: String)
    }
    struct Placed {
        var item: Item
        var sentence: Int
        var order: Int
    }

    var items: [Placed] = []
    var kind: Board.Kind
    var title: String
    var unit: String?
    var sentences: Int
    var boxes: [String: CGRect] = [:]

    static let columns = 4
    static let column: CGFloat = 196
    static let row: CGFloat = 92
    static let band: CGFloat = 230

    init(_ board: Board) {
        kind = board.kind
        title = board.title
        unit = board.unit
        sentences = board.steps.count
        var rank: [String: Int] = [:]
        var slotsUsed: [Int: Int] = [:]
        var maxRank = -1
        var events = 0
        var bars = 0
        var rowY: CGFloat = 0
        var columnsCount = 0
        for (s, pieces) in board.steps.enumerated() {
            var order = 0
            // Flow: place this sentence's boxes from the arrows into them.
            let edges = pieces.compactMap { p -> (String, String)? in
                if case .edge(let a, let b, _) = p { return (a, b) } else { return nil }
            }
            for piece in pieces {
                switch piece {
                case .node(let id, let label):
                    let preds = edges.filter { $0.1 == id }.compactMap { rank[$0.0] }
                    let succs = edges.filter { $0.0 == id }.compactMap { rank[$0.1] }
                    let r: Int
                    if let p = preds.max() { r = p + 1 } else if let q = succs.min() { r = max(q - 1, 0) } else { r = maxRank + 1 }
                    rank[id] = r
                    maxRank = max(maxRank, r)
                    let slot = slotsUsed[r, default: 0]
                    slotsUsed[r] = slot + 1
                    // Slots alternate below and above the middle line: 0, +1, -1, +2...
                    let offset = slot == 0 ? 0 : (slot % 2 == 1 ? (slot + 1) / 2 : -(slot / 2))
                    let col = r % Self.columns
                    let band = r / Self.columns
                    let size = Self.boxSize(label)
                    let center = CGPoint(
                        x: CGFloat(col) * Self.column, y: CGFloat(band) * Self.band + CGFloat(offset) * Self.row)
                    let rect = CGRect(
                        x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width,
                        height: size.height)
                    boxes[id] = rect
                    items.append(Placed(item: .box(id: id, rect: rect, label: label), sentence: s, order: order))
                    order += 1
                case .edge(let a, let b, let label):
                    guard let from = boxes[a], let to = boxes[b] else { continue }
                    let back = (rank[b] ?? 0) <= (rank[a] ?? 0) && (rank[b] ?? 0) / Self.columns == (rank[a] ?? 0) / Self.columns
                    items.append(Placed(item: .arrow(from: from, to: to, label: label, back: back), sentence: s, order: order))
                    order += 1
                case .focus(let id):
                    items.append(Placed(item: .focus(id: id), sentence: s, order: order))
                case .event(let when, let what):
                    items.append(
                        Placed(
                            item: .event(at: CGPoint(x: CGFloat(events) * 168, y: 0), when: when, what: what, below: events % 2 == 0),
                            sentence: s, order: order))
                    events += 1
                    order += 1
                case .columns(let names):
                    columnsCount = names.count
                    let width = Self.cellWidth(columnsCount)
                    for (i, name) in names.enumerated() {
                        let rect = CGRect(x: 150 + CGFloat(i) * width, y: 0, width: width, height: 40)
                        items.append(Placed(item: .cell(rect: rect, text: name, header: true, rule: i == 0), sentence: s, order: order))
                    }
                    rowY = 40
                    order += 1
                case .row(let label, let cells):
                    let width = Self.cellWidth(columnsCount)
                    let height = max(
                        44, ([label] + cells).map { Self.textHeight($0, width: ($0 == label ? 140 : width - 16), size: 15) }.max()! + 18)
                    items.append(
                        Placed(item: .cell(rect: CGRect(x: 0, y: rowY, width: 150, height: height), text: label, header: true, rule: true), sentence: s, order: order))
                    for (i, cell) in cells.enumerated() {
                        let rect = CGRect(x: 150 + CGFloat(i) * width, y: rowY, width: width, height: height)
                        items.append(Placed(item: .cell(rect: rect, text: cell, header: false, rule: false), sentence: s, order: order))
                    }
                    rowY += height
                    order += 1
                case .bar(let label, let value):
                    items.append(Placed(item: .bar(index: bars, label: label, value: value), sentence: s, order: order))
                    bars += 1
                    order += 1
                }
            }
        }
    }

    static func cellWidth(_ n: Int) -> CGFloat { max(110, min(200, (Look.panel.width - 2 * Look.pad - 150) / CGFloat(max(n, 1)))) }

    static func textHeight(_ s: String, width: CGFloat, size: CGFloat) -> CGFloat {
        let a = NSAttributedString(string: s, attributes: [.font: Look.font(size)])
        return ceil(a.boundingRect(with: CGSize(width: width, height: 400), options: [.usesLineFragmentOrigin]).height)
    }

    static func boxSize(_ label: String) -> CGSize {
        let a = NSAttributedString(string: label, attributes: [.font: Look.font(16)])
        let one = a.size().width
        let width = min(max(one + 32, 104), 168)
        let height = textHeight(label, width: width - 24, size: 16) + 24
        return CGSize(width: width, height: max(height, 46))
    }

    /// What's drawn by sentence `k`, in board points: the view fits this.
    func bounds(through k: Int) -> CGRect {
        var r = CGRect.null
        var bars = 0
        for p in items where p.sentence <= k {
            switch p.item {
            case .box(_, let rect, _): r = r.union(rect)
            case .arrow(let a, let b, _, let back): r = r.union(a).union(b); if back { r = r.union(a.offsetBy(dx: 0, dy: -70)) }
            case .event(let at, _, _, _): r = r.union(CGRect(x: at.x - 76, y: at.y - 74, width: 152, height: 148))
            case .cell(let rect, _, _, _): r = r.union(rect)
            case .bar: bars += 1
            case .focus: break
            }
        }
        if kind == .chart { return CGRect(x: 0, y: 0, width: max(CGFloat(bars), 3) * 96, height: 300) }
        if r.isNull { return CGRect(x: -50, y: -30, width: 100, height: 60) }
        // Tables grow down from the top and timelines right from the left: room for five rows
        // or five events is kept from the start, so what's drawn stays put as more arrives.
        if kind == .compare { r = r.union(CGRect(x: 0, y: 0, width: r.width, height: 40 + 5 * 44)) }
        if kind == .timeline { r = r.union(CGRect(x: -76, y: -74, width: 4 * 168 + 152, height: 148)) }
        return r.insetBy(dx: -12, dy: -12)
    }
}

/// Draws a board at time `t` (ms) given when each sentence starts playing.
struct BoardPainter {
    var layout: BoardLayout
    var starts: [Int]
    /// Speaking ended: everything leaves `linger` later, the way it came.
    var over: Int?

    /// The view's scale once everything is drawn, for the smallest-text check.
    func finalScale(panel: CGRect) -> CGFloat {
        let content = CGSize(width: panel.width - 2 * Look.pad, height: panel.height - 2 * Look.pad - 26)
        let b = layout.bounds(through: Int.max)
        return min(content.width / b.width, content.height / b.height, 1.25)
    }

    func sentence(at t: Int) -> Int { (starts.lastIndex { $0 <= t }) ?? -1 }

    func appear(_ p: BoardLayout.Placed, _ t: Int, duration: Double = 200) -> Double {
        guard p.sentence < starts.count else { return 0 }
        return Look.out(Double(t - starts[p.sentence] - p.order * 140) / duration)
    }

    /// The panel's own appearance: 0 before the first piece, 1 once in.
    func panelShown(_ t: Int) -> Double {
        guard let first = layout.items.first, first.sentence < starts.count else { return 0 }
        return Look.out(Double(t - starts[first.sentence] + 60) / 200)
    }

    func draw(in ctx: CGContext, panel: CGRect, t: Int) {
        let k = sentence(at: t)
        guard k >= 0 else { return }
        // The view: fits what's drawn so far; widens on the drawer curve when a piece needs room.
        let content = CGRect(
            x: panel.minX + Look.pad, y: panel.minY + Look.pad + 26, width: panel.width - 2 * Look.pad,
            height: panel.height - 2 * Look.pad - 26)
        func fit(_ b: CGRect) -> (scale: CGFloat, origin: CGPoint) {
            let s = min(content.width / b.width, content.height / b.height, 1.25)
            return (s, CGPoint(x: content.midX - b.midX * s, y: content.midY - b.midY * s))
        }
        let now = fit(layout.bounds(through: k))
        var view = now
        if k > 0 {
            let before = fit(layout.bounds(through: k - 1))
            let x = Look.drawer(Double(t - starts[k]) / 300)
            view.scale = before.scale + (now.scale - before.scale) * x
            view.origin = CGPoint(
                x: before.origin.x + (now.origin.x - before.origin.x) * x,
                y: before.origin.y + (now.origin.y - before.origin.y) * x)
        }
        // Title: small, dim, top-left, like a heading chalked on the board.
        if !layout.title.isEmpty {
            let title = layout.title + (layout.unit.map { "  ·  " + $0 } ?? "")
            text(title, in: CGRect(x: panel.minX + Look.pad, y: panel.minY + 20, width: panel.width - 2 * Look.pad, height: 22),
                 size: 13, color: Look.dim, weight: .semibold, align: .left, alpha: panelShown(t))
        }
        ctx.saveGState()
        ctx.translateBy(x: view.origin.x, y: view.origin.y)
        ctx.scaleBy(x: view.scale, y: view.scale)
        let focused = Set(layout.items.compactMap { p -> String? in
            if case .focus(let id) = p.item, p.sentence == k { return id } else { return nil }
        })
        let maxValue = layout.items.compactMap { p -> Double? in
            if case .bar(_, _, let v) = p.item, p.sentence <= k { return v } else { return nil }
        }.max() ?? 1
        let maxBefore = layout.items.compactMap { p -> Double? in
            if case .bar(_, _, let v) = p.item, p.sentence < k { return v } else { return nil }
        }.max() ?? maxValue
        let barMax = k > 0 ? maxBefore + (maxValue - maxBefore) * Look.drawer(Double(t - starts[k]) / 300) : maxValue
        if layout.kind == .timeline {
            // The axis grows to reach each new event.
            let xs = layout.items.compactMap { p -> (CGFloat, Double)? in
                if case .event(let at, _, _, _) = p.item, p.sentence <= k { return (at.x, appear(p, t, duration: 260)) } else { return nil }
            }
            if let last = xs.last {
                let reach = (xs.dropLast().last?.0 ?? last.0 - 60) + (last.0 + 60 - (xs.dropLast().last?.0 ?? last.0 - 60)) * last.1
                line(ctx, from: CGPoint(x: -60, y: 0), to: CGPoint(x: reach, y: 0), color: Look.dim, width: 2)
            }
        }
        for p in layout.items where p.sentence <= k {
            let a = appear(p, t, duration: { if case .arrow = p.item { 260 } else { 200 } }())
            guard a > 0 else { continue }
            let current = p.sentence == k
            switch p.item {
            case .box(let id, let rect, let label):
                let hot = current || focused.contains(id)
                let r = scaled(rect, 0.96 + 0.04 * a)
                ctx.setAlpha(a)
                let path = CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil)
                ctx.addPath(path); ctx.setFillColor(Look.boxFill.cgColor); ctx.fillPath()
                ctx.addPath(path); ctx.setStrokeColor((hot ? Look.ink : Look.chalk.withAlphaComponent(0.8)).cgColor)
                ctx.setLineWidth(hot ? 3 : 2); ctx.strokePath()
                ctx.setAlpha(1)
                text(label, in: r.insetBy(dx: 12, dy: 0), size: 16, color: .white, weight: .semibold, align: .center, alpha: a, vcenter: true)
            case .arrow(let from, let to, let label, let back):
                arrow(ctx, from: from, to: to, back: back, progress: a, color: current ? Look.ink : Look.chalk.withAlphaComponent(0.8))
                if let label {
                    // Same row: above the arrow (higher for a curved back edge). Across rows: beside the
                    // line, nearer its head, clear of the elbows that run between the rows.
                    let mid = abs(from.midY - to.midY) > 1
                        ? CGPoint(x: from.midX + 0.7 * (to.midX - from.midX) + 56, y: from.midY + 0.7 * (to.midY - from.midY))
                        : CGPoint(x: (from.midX + to.midX) / 2, y: back ? min(from.minY, to.minY) - 46 : min(from.minY, to.minY) - 14)
                    text(label, in: CGRect(x: mid.x - 70, y: mid.y - 10, width: 140, height: 20), size: 12, color: Look.dim,
                         weight: .medium, align: .center, alpha: Look.out(Double(t - starts[p.sentence] - 200) / 200))
                }
            case .event(let at, let when, let what, let below):
                let c = current ? Look.ink : Look.chalk
                ctx.setAlpha(a)
                let r = 7 * (0.96 + 0.04 * a)
                ctx.setFillColor(c.cgColor); ctx.fillEllipse(in: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r))
                ctx.setAlpha(1)
                let whenRect = CGRect(x: at.x - 76, y: below ? at.y - 40 : at.y + 16, width: 152, height: 24)
                let whatRect = CGRect(x: at.x - 76, y: below ? at.y + 16 : at.y - 74, width: 152, height: 58)
                text(when, in: whenRect, size: 17, color: c, weight: .bold, align: .center, alpha: a)
                text(what, in: whatRect, size: 14, color: .white, weight: .medium, align: .center, alpha: a, bottom: !below)
            case .cell(let rect, let s, let header, let rule):
                let c: NSColor = current ? (header ? Look.ink : .white) : (header ? Look.dim : NSColor(white: 1, alpha: 0.85))
                if rule || header && rect.minY == 0 {
                    line(ctx, from: CGPoint(x: 0, y: rect.maxY), to: CGPoint(x: 150 + 3 * BoardLayout.cellWidth(3), y: rect.maxY),
                         color: NSColor(white: 1, alpha: 0.18 * a), width: 1)
                }
                text(s, in: rect.insetBy(dx: 8, dy: 9), size: header && rect.minY == 0 ? 15 : 15, color: c,
                     weight: header ? .semibold : .regular, align: .left, alpha: a)
            case .bar(let index, let label, let value):
                let x = CGFloat(index) * 96 + 20
                let full = CGFloat(value / max(barMax, 0.0001)) * 240 * CGFloat(a)
                let rect = CGRect(x: x, y: 260 - full, width: 56, height: full)
                ctx.setFillColor((current ? Look.ink : Look.chalk.withAlphaComponent(0.85)).cgColor)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: min(6, full / 2), transform: nil)); ctx.fillPath()
                text(label, in: CGRect(x: x - 20, y: 268, width: 96, height: 22), size: 13, color: Look.dim, weight: .medium, align: .center, alpha: a)
                text(Self.number(value), in: CGRect(x: x - 20, y: 260 - full - 24, width: 96, height: 20), size: 14,
                     color: .white, weight: .semibold, align: .center, alpha: a)
            case .focus: break
            }
        }
        ctx.restoreGState()
    }

    static func number(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }

    func scaled(_ r: CGRect, _ s: CGFloat) -> CGRect {
        CGRect(x: r.midX - r.width * s / 2, y: r.midY - r.height * s / 2, width: r.width * s, height: r.height * s)
    }

    func line(_ ctx: CGContext, from: CGPoint, to: CGPoint, color: NSColor, width: CGFloat) {
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(width); ctx.setLineCap(.round)
        ctx.move(to: from); ctx.addLine(to: to); ctx.strokePath()
    }

    /// Where the line between two boxes' centres leaves `r`.
    static func clip(_ r: CGRect, toward p: CGPoint, gap: CGFloat = 6) -> CGPoint {
        let c = CGPoint(x: r.midX, y: r.midY)
        let dx = p.x - c.x, dy = p.y - c.y
        guard dx != 0 || dy != 0 else { return c }
        let tx = dx == 0 ? .infinity : (r.width / 2 + gap) / abs(dx)
        let ty = dy == 0 ? .infinity : (r.height / 2 + gap) / abs(dy)
        let t = min(tx, ty)
        return CGPoint(x: c.x + dx * t, y: c.y + dy * t)
    }

    func arrow(_ ctx: CGContext, from: CGRect, to: CGRect, back: Bool, progress: Double, color: NSColor) {
        let path = CGMutablePath()
        var end: CGPoint, tangent: CGPoint
        if back {
            // A loop back over the top: up from one box, across, down into the other.
            let a = CGPoint(x: from.midX, y: from.minY - 6), b = CGPoint(x: to.midX, y: to.minY - 6)
            let top = min(from.minY, to.minY) - 56
            path.move(to: a)
            path.addCurve(to: b, control1: CGPoint(x: a.x, y: top), control2: CGPoint(x: b.x, y: top))
            end = b; tangent = CGPoint(x: 0, y: 1)
        } else if to.minY > from.maxY + 40 && abs(to.midX - from.midX) > from.width {
            // Wrapped to the next row: down, across the gap between rows, down into it.
            let a = CGPoint(x: from.midX, y: from.maxY + 6), b = CGPoint(x: to.midX, y: to.minY - 8)
            let gap = (from.maxY + to.minY) / 2
            path.move(to: a); path.addLine(to: CGPoint(x: a.x, y: gap))
            path.addLine(to: CGPoint(x: b.x, y: gap)); path.addLine(to: b)
            end = b; tangent = CGPoint(x: 0, y: 1)
        } else {
            let a = Self.clip(from, toward: CGPoint(x: to.midX, y: to.midY))
            let b = Self.clip(to, toward: CGPoint(x: from.midX, y: from.midY), gap: 8)
            path.move(to: a); path.addLine(to: b)
            end = b
            let len = max(hypot(b.x - a.x, b.y - a.y), 0.001)
            tangent = CGPoint(x: (b.x - a.x) / len, y: (b.y - a.y) / len)
        }
        // Draw on like a pen: a dash that grows.
        let length: CGFloat = back ? 400 : abs(from.midX - to.midX) + abs(from.midY - to.midY) + 20
        ctx.saveGState()
        ctx.setLineDash(phase: 0, lengths: [length * CGFloat(progress), 10000])
        ctx.addPath(path); ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(2.5); ctx.setLineCap(.round); ctx.strokePath()
        ctx.restoreGState()
        // The head, once the shaft is mostly there.
        let h = Look.out((progress - 0.6) / 0.4)
        guard h > 0 else { return }
        let size: CGFloat = 11
        let left = CGPoint(x: end.x - tangent.x * size - tangent.y * size * 0.6, y: end.y - tangent.y * size + tangent.x * size * 0.6)
        let right = CGPoint(x: end.x - tangent.x * size + tangent.y * size * 0.6, y: end.y - tangent.y * size - tangent.x * size * 0.6)
        ctx.setAlpha(h)
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(2.5); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.move(to: left); ctx.addLine(to: end); ctx.addLine(to: right); ctx.strokePath()
        ctx.setAlpha(1)
    }

    func text(
        _ s: String, in rect: CGRect, size: CGFloat, color: NSColor, weight: NSFont.Weight, align: NSTextAlignment,
        alpha: Double, vcenter: Bool = false, bottom: Bool = false
    ) {
        guard alpha > 0 else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Look.font(size, weight), .foregroundColor: color.withAlphaComponent(color.alphaComponent * alpha),
            .paragraphStyle: style,
        ]
        let a = NSAttributedString(string: s, attributes: attrs)
        var r = rect
        let h = a.boundingRect(with: CGSize(width: rect.width, height: 400), options: [.usesLineFragmentOrigin]).height
        if vcenter { r = CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h + 2) }
        if bottom { r = CGRect(x: rect.minX, y: rect.maxY - h, width: rect.width, height: h + 2) }
        a.draw(with: r, options: [.usesLineFragmentOrigin])
    }
}
