import AppKit
import MorseCore

/// The board's pieces at one moment, in board points (`BoardPainter` has set up the view).
@MainActor
struct BoardPieces {
    let painter: BoardPainter
    let ctx: CGContext
    /// The step the voice is on.
    let step: Int
    let t: Double

    private var layout: BoardLayout { painter.layout }
    private var style: BoardStyle { painter.style }

    func draw() {
        let focused = Set(
            layout.items.compactMap { placed -> String? in
                if case .focus(let id) = placed.item, placed.step == step { id } else { nil }
            })
        if layout.kind == .timeline { axis() }
        let top = barTop()
        for placed in layout.items where placed.step <= step {
            let now = placed.step == step
            switch placed.item {
            case .box(let id, let rect, let label):
                box(rect, label: label, hot: now || focused.contains(id), p: painter.progress(placed, at: t))
            case .arrow(let from, let to, let label, let back):
                let p = painter.progress(placed, at: t, stroke: true)
                arrow(from: from, to: to, back: back, p: p, color: now ? style.ink : style.chalk)
                if let label {
                    edgeLabel(label, from: from, to: to, back: back, p: painter.progress(placed, at: t - 0.12))
                }
            case .event(let at, let when, let what, let below):
                event(at: at, when: when, what: what, below: below, hot: now, p: painter.progress(placed, at: t))
            case .cell(let rect, let text, let header, let rule):
                cell(rect, text: text, header: header, rule: rule, hot: now, p: painter.progress(placed, at: t))
            case .bar(let index, let label, let value):
                bar(index, label: label, value: value, top: top, hot: now, p: painter.progress(placed, at: t))
            case .focus: break
            }
        }
    }

    // MARK: - Pieces

    private func box(_ rect: CGRect, label: String, hot: Bool, p: Double) {
        guard p > 0 else { return }
        let r = grown(rect, p)
        ctx.saveGState()
        ctx.setAlpha(p)
        let path = CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(style.box)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(hot ? style.ink : style.chalk)
        ctx.setLineWidth(hot ? 3 : 2)
        ctx.strokePath()
        ctx.restoreGState()
        painter.text(
            label, in: r.insetBy(dx: 12, dy: 0), size: 16, color: style.chalk, weight: .semibold, align: .center,
            alpha: p,
            middle: true)
    }

    private func edgeLabel(_ label: String, from: CGRect, to: CGRect, back: Bool, p: Double) {
        // Same row: above the arrow (higher over a loop). Across rows: beside the line, near
        // its head, clear of the elbows between the rows.
        let middle: CGPoint
        if to.maxY < from.minY - 40 {
            // Above the lane the arrow runs along.
            middle = CGPoint(x: (from.minX - Self.detour + to.midX) / 2, y: (to.maxY + from.minY) / 2 - 22 - 14)
        } else if abs(from.midY - to.midY) > 1 {
            middle = CGPoint(
                x: from.midX + 0.7 * (to.midX - from.midX) + 56, y: from.midY + 0.7 * (to.midY - from.midY))
        } else {
            middle = CGPoint(x: (from.midX + to.midX) / 2, y: min(from.minY, to.minY) - (back ? 46 : 14))
        }
        painter.text(
            label, in: CGRect(x: middle.x - 70, y: middle.y - 10, width: 140, height: 20), size: 13, color: style.dim,
            weight: .medium, align: .center, alpha: p)
    }

    private func event(at: CGPoint, when: String, what: String, below: Bool, hot: Bool, p: Double) {
        guard p > 0 else { return }
        let color = hot ? style.ink : style.chalk
        ctx.saveGState()
        ctx.setAlpha(p)
        let r = 7 * (BoardMotion.startScale + (1 - BoardMotion.startScale) * p)
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r))
        ctx.restoreGState()
        let whenBox = CGRect(x: at.x - 70, y: below ? at.y - 40 : at.y + 16, width: 140, height: 24)
        let whatBox = CGRect(x: at.x - 70, y: below ? at.y + 16 : at.y - 74, width: 140, height: 58)
        painter.text(when, in: whenBox, size: 17, color: color, weight: .bold, align: .center, alpha: p)
        painter.text(
            what, in: whatBox, size: 15, color: style.chalk, weight: .medium, align: .center, alpha: p, bottom: !below)
    }

    /// The line events sit on, reaching each new one as it arrives.
    private func axis() {
        let events = layout.items.compactMap { placed -> (x: CGFloat, p: Double)? in
            guard case .event(let at, _, _, _) = placed.item, placed.step <= step else { return nil }
            return (at.x, painter.progress(placed, at: t, stroke: true))
        }
        guard let last = events.last else { return }
        let from = events.dropLast().last.map { $0.x } ?? last.x - 60
        let reach = from + (last.x + 60 - from) * last.p
        line(from: CGPoint(x: -60, y: 0), to: CGPoint(x: reach, y: 0), color: style.dim, width: 2)
    }

    private func cell(_ rect: CGRect, text: String, header: Bool, rule: Bool, hot: Bool, p: Double) {
        guard p > 0 else { return }
        let top = rect.minY == 0
        if rule || (header && top) {
            line(
                from: CGPoint(x: 0, y: rect.maxY), to: CGPoint(x: layout.tableWidth, y: rect.maxY),
                color: style.theme.line.cg.copy(alpha: style.theme.line.a * p) ?? style.theme.line.cg, width: 1)
        }
        let color: CGColor = hot ? (header ? style.ink : style.chalk) : (header ? style.dim : style.chalk)
        painter.text(
            text, in: rect.insetBy(dx: 8, dy: 9), size: 15, color: color, weight: header ? .semibold : .regular,
            align: .left, alpha: p)
    }

    /// The tallest bar so far, eased up on the drawer curve when a bigger one arrives.
    private func barTop() -> Double {
        let values = layout.items.compactMap { placed -> (step: Int, value: Double)? in
            if case .bar(_, _, let value) = placed.item, placed.step <= step { (placed.step, value) } else { nil }
        }
        let now = max(values.map(\.value).max() ?? 1, 0.0001)
        let before = values.filter { $0.step < step }.map(\.value).max() ?? now
        guard step > 0, step < painter.starts.count, !painter.reduceMotion else { return now }
        let p = BoardMotion.view.curve.value(at: (t - painter.starts[step]) / BoardMotion.view.duration)
        return before + (now - before) * p
    }

    private func bar(_ index: Int, label: String, value: Double, top: Double, hot: Bool, p: Double) {
        guard p > 0 else { return }
        let base = BoardLayout.barHeight
        let x = CGFloat(index) * BoardLayout.barGap + 20
        let height = CGFloat(min(value / top, 1)) * base * (painter.reduceMotion ? 1 : CGFloat(p))
        let rect = CGRect(x: x, y: base - height, width: 56, height: height)
        ctx.saveGState()
        ctx.setAlpha(painter.reduceMotion ? p : 1)
        ctx.setFillColor(hot ? style.ink : style.chalk)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: min(6, height / 2), transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
        painter.text(
            label, in: CGRect(x: x - 20, y: base + 8, width: 96, height: 22), size: 13, color: style.dim,
            weight: .medium, align: .center, alpha: p)
        painter.text(
            Self.number(value), in: CGRect(x: x - 20, y: base - height - 24, width: 96, height: 20), size: 14,
            color: style.chalk, weight: .semibold, align: .center, alpha: p)
    }

    static func number(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        return String(format: "%.1f", value)
    }

    // MARK: - Lines

    /// How far an arrow back up to an earlier row runs out to the left of its box.
    nonisolated static let detour: CGFloat = 26

    private func grown(_ rect: CGRect, _ p: Double) -> CGRect {
        guard !painter.reduceMotion else { return rect }
        let s = BoardMotion.startScale + (1 - BoardMotion.startScale) * CGFloat(p)
        return CGRect(
            x: rect.midX - rect.width * s / 2, y: rect.midY - rect.height * s / 2, width: rect.width * s,
            height: rect.height * s)
    }

    private func line(from: CGPoint, to: CGPoint, color: CGColor, width: CGFloat) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.move(to: from)
        ctx.addLine(to: to)
        ctx.strokePath()
    }

    /// Where the line from `rect`'s centre toward `point` leaves it, `gap` outside.
    static func edge(of rect: CGRect, toward point: CGPoint, gap: CGFloat = 6) -> CGPoint {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let dx = point.x - center.x
        let dy = point.y - center.y
        guard dx != 0 || dy != 0 else { return center }
        let tx = dx == 0 ? .infinity : (rect.width / 2 + gap) / abs(dx)
        let ty = dy == 0 ? .infinity : (rect.height / 2 + gap) / abs(dy)
        let k = min(tx, ty)
        return CGPoint(x: center.x + dx * k, y: center.y + dy * k)
    }

    /// The arrow's path, its end and the direction it arrives in.
    static func route(from: CGRect, to: CGRect, back: Bool) -> (path: CGPath, end: CGPoint, toward: CGVector) {
        let path = CGMutablePath()
        if back {
            // Back along the row: up from one box, over, down into the other.
            let a = CGPoint(x: from.midX, y: from.minY - 6)
            let b = CGPoint(x: to.midX, y: to.minY - 6)
            let top = min(from.minY, to.minY) - 56
            path.move(to: a)
            path.addCurve(to: b, control1: CGPoint(x: a.x, y: top), control2: CGPoint(x: b.x, y: top))
            return (path, b, CGVector(dx: 0, dy: 1))
        }
        if to.maxY < from.minY - 40 {
            // Back up to an earlier row: out of the box's left side, up outside the arrow that
            // wraps down into it, along a lane just above the rows' gap, up into the target.
            // Crosses nothing.
            let lane = (to.maxY + from.minY) / 2 - 22
            let a = CGPoint(x: from.minX - 6, y: from.midY)
            let side = from.minX - BoardPieces.detour
            let b = CGPoint(x: to.midX, y: to.maxY + 8)
            path.move(to: a)
            path.addLine(to: CGPoint(x: side, y: a.y))
            path.addLine(to: CGPoint(x: side, y: lane))
            path.addLine(to: CGPoint(x: b.x, y: lane))
            path.addLine(to: b)
            return (path, b, CGVector(dx: 0, dy: -1))
        }
        if to.minY > from.maxY + 40, abs(to.midX - from.midX) > from.width {
            // Onto the next row: down, along the gap between rows, down into it.
            let a = CGPoint(x: from.midX, y: from.maxY + 6)
            let b = CGPoint(x: to.midX, y: to.minY - 8)
            let gap = (from.maxY + to.minY) / 2
            path.move(to: a)
            path.addLine(to: CGPoint(x: a.x, y: gap))
            path.addLine(to: CGPoint(x: b.x, y: gap))
            path.addLine(to: b)
            return (path, b, CGVector(dx: 0, dy: 1))
        }
        let a = edge(of: from, toward: CGPoint(x: to.midX, y: to.midY))
        let b = edge(of: to, toward: CGPoint(x: from.midX, y: from.midY), gap: 8)
        path.move(to: a)
        path.addLine(to: b)
        let length = max(hypot(b.x - a.x, b.y - a.y), 0.001)
        return (path, b, CGVector(dx: (b.x - a.x) / length, dy: (b.y - a.y) / length))
    }

    private func arrow(from: CGRect, to: CGRect, back: Bool, p: Double, color: CGColor) {
        guard p > 0 else { return }
        let (path, end, toward) = Self.route(from: from, to: to, back: back)
        let length: CGFloat = back ? 420 : abs(from.midX - to.midX) + abs(from.midY - to.midY) + 120
        ctx.saveGState()
        if painter.reduceMotion {
            ctx.setAlpha(p)
        } else {
            // A dash that grows: drawn on like a pen.
            ctx.setLineDash(phase: 0, lengths: [length * CGFloat(p), 100_000])
        }
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(2.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
        // The head, once the shaft is most of the way.
        let head = painter.reduceMotion ? p : MarkMotion.draw.curve.value(at: (p - 0.6) / 0.4)
        guard head > 0 else { return }
        let size: CGFloat = 11
        let left = CGPoint(
            x: end.x - toward.dx * size - toward.dy * size * 0.6, y: end.y - toward.dy * size + toward.dx * size * 0.6)
        let right = CGPoint(
            x: end.x - toward.dx * size + toward.dy * size * 0.6, y: end.y - toward.dy * size - toward.dx * size * 0.6)
        ctx.saveGState()
        ctx.setAlpha(head)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(2.5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: left)
        ctx.addLine(to: end)
        ctx.addLine(to: right)
        ctx.strokePath()
        ctx.restoreGState()
    }
}
