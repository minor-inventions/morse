import AppKit
import MorseCore

/// The board at any moment, drawn with Core Graphics (ADR 0036, docs/design/board.md). The
/// live panel calls this every frame while something moves and the film calls it for each
/// frame it saves, so what's filmed is what's shown.
///
/// Inside the glass: a dot grid, the title with a dot of ink, and the frame the picture sits
/// on. The current step is in ink, the rest in chalk. Each piece fades in from 96% (arrows
/// draw on like a pen), one after another within a step, and Morse's cursor moves to the
/// newest. The view fits what's drawn so far to the frame's width, top first; when a piece
/// needs room the panel grows down and the view widens, both on the drawer curve, so nothing
/// drawn ever moves on the board itself, only the camera. The glass and the panel's own fade
/// are the window's (`GlassPanel`).
@MainActor
public struct BoardPainter {
    public var layout: BoardLayout
    /// When each step started, in seconds on the caller's clock.
    public var starts: [Double]
    /// When the board started leaving, if it is.
    public var leaving: Double?
    public var reduceMotion: Bool
    public var style: BoardStyle

    public init(
        layout: BoardLayout, starts: [Double], leaving: Double? = nil, reduceMotion: Bool = false,
        style: BoardStyle = .morse
    ) {
        self.layout = layout
        self.starts = starts
        self.leaving = leaving
        self.reduceMotion = reduceMotion
        self.style = style
    }

    /// Whether anything still moves at `t`, so the live panel can stop redrawing.
    public func moving(at t: Double) -> Bool {
        if let leaving { return t < leaving + BoardMotion.panelOut.duration }
        guard let last = starts.last else { return false }
        return t < last + BoardMotion.stagger * 2 + BoardMotion.view.duration + 0.05
    }

    /// Gone: it has left.
    public func gone(at t: Double) -> Bool {
        guard let leaving else { return false }
        return t >= leaving + (reduceMotion ? BoardMotion.reducedOut : BoardMotion.panelOut).duration
    }

    /// The view's scale once everything is drawn, for the smallest-text check.
    public func finalScale() -> CGFloat { fit(layout.bounds(through: Int.max)).scale }

    /// The panel's height at `t`: what's drawn by then, and the frame round it.
    public func panelHeight(at t: Double) -> CGFloat { BoardStyle.panelHeight(content: view(at: t).height) }

    /// `origin`: the panel's top-left, in a flipped (top-left origin) context.
    public func draw(in ctx: CGContext, origin: CGPoint, at t: Double) {
        let step = starts.lastIndex { $0 <= t } ?? -1
        guard step >= 0, !gone(at: t) else { return }
        let view = view(at: t)
        let panel = CGRect(
            origin: origin, size: CGSize(width: style.size.width, height: BoardStyle.panelHeight(content: view.height)))
        ctx.saveGState()
        defer { ctx.restoreGState() }
        BoardChrome(style: style, ctx: ctx).draw(
            panel: panel, title: layout.title + (layout.unit.map { "  ·  " + $0 } ?? ""))
        let frame = BoardStyle.frame(in: panel)
        ctx.saveGState()
        ctx.addPath(
            CGPath(
                roundedRect: frame, cornerWidth: BoardStyle.frameCorner, cornerHeight: BoardStyle.frameCorner,
                transform: nil))
        ctx.clip()
        let area = frame.insetBy(dx: BoardStyle.pad, dy: BoardStyle.pad)
        ctx.translateBy(x: area.minX + view.origin.x, y: area.minY + view.origin.y)
        ctx.scaleBy(x: view.scale, y: view.scale)
        BoardPieces(painter: self, ctx: ctx, step: step, t: t).draw()
        ctx.restoreGState()
        let tip = cursor(at: t, step: step)
        BoardChrome(style: style, ctx: ctx).cursor(
            at: CGPoint(
                x: area.minX + view.origin.x + tip.x * view.scale, y: area.minY + view.origin.y + tip.y * view.scale))
    }

    /// How the picture sits in the frame: its scale, where its origin goes from the frame's
    /// content corner, and how tall it is there.
    struct View {
        var scale: CGFloat
        var origin: CGPoint
        var height: CGFloat
    }

    /// The view at `t`, moving from the last step's to this one's on the drawer curve.
    func view(at t: Double) -> View {
        let step = max(0, starts.lastIndex { $0 <= t } ?? 0)
        var view = fit(layout.bounds(through: step))
        if step > 0, !reduceMotion {
            let before = fit(layout.bounds(through: step - 1))
            let p = BoardMotion.view.curve.value(at: (t - starts[step]) / BoardMotion.view.duration)
            view.scale = before.scale + (view.scale - before.scale) * p
            view.origin.x = before.origin.x + (view.origin.x - before.origin.x) * p
            view.origin.y = before.origin.y + (view.origin.y - before.origin.y) * p
            view.height = before.height + (view.height - before.height) * p
        }
        return view
    }

    /// Fits `bounds` to the frame's width, top first, no bigger than 125% and no taller than
    /// the panel at its largest leaves room for.
    func fit(_ bounds: CGRect) -> View {
        let room = BoardStyle.content
        let scale = min(room.width / bounds.width, room.height / bounds.height, 1.25)
        return View(
            scale: scale, origin: CGPoint(x: room.width / 2 - bounds.midX * scale, y: -bounds.minY * scale),
            height: bounds.height * scale)
    }

    /// Where the cursor points at `t`, in board points: the newest piece's bottom-right
    /// corner, moving there from the last one's.
    func cursor(at t: Double, step: Int) -> CGPoint {
        let now = newest(step)
        guard step > 0, !reduceMotion else { return now }
        let before = newest(step - 1)
        let p = BoardMotion.view.curve.value(at: (t - starts[step]) / BoardMotion.view.duration)
        return CGPoint(x: before.x + (now.x - before.x) * p, y: before.y + (now.y - before.y) * p)
    }

    private func newest(_ step: Int) -> CGPoint {
        var area = CGRect.null
        for placed in layout.items where placed.step == step {
            switch placed.item {
            case .box(_, let rect, _), .cell(let rect, _, _, _): area = area.union(rect)
            case .arrow(_, let to, _, _): area = area.union(to)
            case .event(let at, _, _, _): area = area.union(CGRect(x: at.x - 16, y: at.y - 16, width: 32, height: 32))
            case .bar(let index, _, _):
                let x = CGFloat(index) * BoardLayout.barGap + 20
                area = area.union(
                    CGRect(x: x, y: BoardLayout.barHeight / 2, width: 56, height: BoardLayout.barHeight / 2))
            case .focus(let id): if let box = layout.boxes[id] { area = area.union(box) }
            }
        }
        if area.isNull { area = layout.bounds(through: step) }
        return CGPoint(x: area.maxX - 6, y: area.maxY - 6)
    }

    /// How far a piece has come in, 0 to 1, `t` seconds in.
    func progress(_ placed: BoardLayout.Placed, at t: Double, stroke: Bool = false) -> Double {
        guard placed.step < starts.count else { return 0 }
        if reduceMotion {
            return BoardMotion.reducedIn.curve.value(at: (t - starts[placed.step]) / BoardMotion.reducedIn.duration)
        }
        let delay = Double(min(placed.order, 2)) * BoardMotion.stagger
        let timing = stroke ? BoardMotion.stroke : BoardMotion.piece
        return timing.curve.value(at: (t - starts[placed.step] - delay) / timing.duration)
    }

    func text(
        _ string: String, in rect: CGRect, size: CGFloat, color: CGColor, weight: NSFont.Weight,
        align: NSTextAlignment, alpha: Double = 1, middle: Bool = false, bottom: Bool = false
    ) {
        guard alpha > 0 else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = align
        paragraph.lineBreakMode = .byWordWrapping
        let words = NSAttributedString(
            string: string,
            attributes: [
                .font: BoardStyle.font(size, weight),
                .foregroundColor: NSColor(cgColor: color.copy(alpha: color.alpha * alpha) ?? color) ?? .white,
                .paragraphStyle: paragraph,
            ])
        let height = words.boundingRect(
            with: CGSize(width: rect.width, height: 400), options: [.usesLineFragmentOrigin]
        ).height
        var box = rect
        if middle { box = CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height + 2) }
        if bottom { box = CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height + 2) }
        words.draw(with: box, options: [.usesLineFragmentOrigin])
    }
}
