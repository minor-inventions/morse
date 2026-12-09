import AppKit
import MorseCore

/// The board at any moment, drawn with Core Graphics (ADR 0036). The live panel calls this
/// every frame while something moves and the film calls it for each frame it saves, so
/// what's filmed is what's shown.
///
/// The current step is in ink, the rest in chalk. Each piece fades in from 96% (arrows draw
/// on like a pen), one after another within a step. The view fits what's drawn so far and
/// widens on the drawer curve when a piece needs room, so nothing drawn ever moves on the
/// board itself, only the camera.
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
    public func finalScale() -> CGFloat {
        fit(layout.bounds(through: Int.max), in: content(CGRect(origin: .zero, size: style.size))).scale
    }

    /// `frame`: the panel, in a flipped (top-left origin) context.
    public func draw(in ctx: CGContext, frame: CGRect, at t: Double) {
        let step = starts.lastIndex { $0 <= t } ?? -1
        guard step >= 0, !gone(at: t) else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // The panel: in and out from 96%, about its centre.
        let shown: Double
        var scale: CGFloat = 1
        if let leaving {
            let timing = reduceMotion ? BoardMotion.reducedOut : BoardMotion.panelOut
            let p = timing.curve.value(at: (t - leaving) / timing.duration)
            shown = 1 - p
            if !reduceMotion { scale = 1 - (1 - BoardMotion.startScale) * p }
        } else {
            let timing = reduceMotion ? BoardMotion.reducedIn : BoardMotion.panelIn
            let p = timing.curve.value(at: (t - starts[0]) / timing.duration)
            shown = p
            if !reduceMotion { scale = BoardMotion.startScale + (1 - BoardMotion.startScale) * p }
        }
        ctx.setAlpha(shown)
        ctx.translateBy(x: frame.midX, y: frame.midY)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -frame.midX, y: -frame.midY)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        panel(ctx, frame)
        if !layout.title.isEmpty {
            let title = layout.title + (layout.unit.map { "  ·  " + $0 } ?? "")
            text(
                title,
                in: CGRect(
                    x: frame.minX + BoardStyle.pad, y: frame.minY + 20, width: frame.width - 2 * BoardStyle.pad,
                    height: 22), size: 13, color: style.dim, weight: .semibold, align: .left)
        }
        let area = content(frame)
        var view = fit(layout.bounds(through: step), in: area)
        if step > 0, !reduceMotion {
            let before = fit(layout.bounds(through: step - 1), in: area)
            let p = BoardMotion.view.curve.value(at: (t - starts[step]) / BoardMotion.view.duration)
            view.scale = before.scale + (view.scale - before.scale) * p
            view.origin.x = before.origin.x + (view.origin.x - before.origin.x) * p
            view.origin.y = before.origin.y + (view.origin.y - before.origin.y) * p
        }
        ctx.translateBy(x: view.origin.x, y: view.origin.y)
        ctx.scaleBy(x: view.scale, y: view.scale)
        BoardPieces(painter: self, ctx: ctx, step: step, t: t).draw()
    }

    /// Inside the panel, under the title.
    func content(_ frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX + BoardStyle.pad, y: frame.minY + BoardStyle.pad + BoardStyle.titleRoom,
            width: frame.width - 2 * BoardStyle.pad, height: frame.height - 2 * BoardStyle.pad - BoardStyle.titleRoom)
    }

    func fit(_ bounds: CGRect, in area: CGRect) -> (scale: CGFloat, origin: CGPoint) {
        let scale = min(area.width / bounds.width, area.height / bounds.height, 1.25)
        return (scale, CGPoint(x: area.midX - bounds.midX * scale, y: area.midY - bounds.midY * scale))
    }

    private func panel(_ ctx: CGContext, _ frame: CGRect) {
        let path = CGPath(
            roundedRect: frame, cornerWidth: BoardStyle.corner, cornerHeight: BoardStyle.corner, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
        ctx.addPath(path)
        ctx.setFillColor(style.fill)
        ctx.fillPath()
        ctx.restoreGState()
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
