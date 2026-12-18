import AppKit
import MorseCore
import QuartzCore

/// One mark's layers on one display, and how each part enters and leaves. The live
/// overlay animates these with Core Animation; the film sets the same values frame by
/// frame (`pose`), so what's filmed is what's shown.
@MainActor
public final class DrawnMark {
    /// How one part moves.
    enum Part {
        /// A stroke drawing on (`strokeEnd` 0 → 1), and pulling back to leave.
        case stroke(CAShapeLayer, delay: Double)
        /// A capsule or wash: fades in from 96% size, about its own centre.
        case grow(CALayer, delay: Double)
        /// The pointer: fades in sliding the last few points towards what it points at.
        case slide(CALayer, by: CGVector, delay: Double)
    }

    /// Holds the mark's layers; the size of the display.
    public let root = CALayer()
    private(set) var parts: [Part] = []
    public let placed: Placed
    private(set) var finger: CAShapeLayer?
    private(set) var companion: CursorMotion?

    /// `rect`: the target in this display's view coordinates (bottom-left origin).
    /// `bounds`: the display's view. `avoid`: what's beside the target, in the same
    /// coordinates, for pointers, arrows and labels to keep off (`ArrowGeometry`).
    public init(
        _ placed: Placed, at rect: CGRect, in bounds: CGRect, avoid: [CGRect] = [], style: MarkStyle, scale: CGFloat
    ) {
        self.placed = placed
        root.frame = bounds
        root.contentsScale = scale
        switch placed.kind {
        case .circle:
            ring(around: rect, style: style)
            if placed.assisted {
                cursor(.tap, at: rect.insetBy(dx: -8, dy: -8), avoid: avoid, style: style)
            }
        case .underline: underline(rect, style: style)
        case .highlight:
            if let text = placed.text {
                var reading = style
                reading.fontSize = 20
                reading.words = style.capsule
                let lens = Self.capsule(text, style: reading, scale: scale)
                if lens.bounds.width <= 190,
                    cursor(.read(lens.bounds.size), at: rect, avoid: avoid, style: style, lens: lens)
                {
                    break
                }
            }
            wash(rect, style: style)
        case .point:
            let intent: CursorPlan.Intent =
                switch placed.aim {
                case .pixel: .indicate
                case .precise: .precise
                case .control: max(rect.width, rect.height) <= 16 ? .precise : .point
                }
            if !cursor(intent, at: rect, avoid: avoid, style: style) {
                pointer(at: rect, in: bounds, avoid: avoid, style: style)
            }
        case .arrow:
            arrow(to: rect, text: placed.text, in: bounds, avoid: avoid, style: style, scale: scale)
        case .label:
            if let text = placed.text {
                label(text, beside: rect, in: bounds, avoid: avoid, style: style, scale: scale)
            }
        case .clear: break
        }
    }

    // MARK: - Shapes

    @discardableResult
    private func cursor(
        _ intent: CursorPlan.Intent, at rect: CGRect, avoid: [CGRect], style: MarkStyle, lens: CALayer? = nil
    ) -> Bool {
        guard let plan = CursorPlan.choose(for: rect, in: root.bounds, avoiding: avoid, intent: intent) else {
            return false
        }
        let art = CursorArt(plan: plan, style: style, scale: root.contentsScale)
        let arrival = CGVector(dx: 5 * plan.out.dx, dy: 5 * plan.out.dy)
        let tool = art.tool(lens: lens)
        if plan.tool == .hand { finger = tool as? CAShapeLayer }
        let face = art.face()
        companion = CursorMotion(face: face, tool: tool, plan: plan)
        for (piece, delay) in [(face, 0.0), (tool, 0.035)] {
            let wrapper = CALayer()
            wrapper.frame = root.bounds
            wrapper.addSublayer(piece)
            root.addSublayer(wrapper)
            parts.append(.slide(wrapper, by: arrival, delay: delay))
        }
        if plan.tool == .laser {
            let (line, spot) = art.beam()
            root.addSublayer(line)
            root.addSublayer(spot)
            parts.append(.stroke(line, delay: 0.10))
            parts.append(.grow(spot, delay: 0.22))
        }
        return true
    }

    private func outline(_ path: CGPath, style: MarkStyle, width: CGFloat) -> [CAShapeLayer] {
        [(style.halo, width + style.haloWidth * 2), (style.ink, width)].map { color, lineWidth in
            let layer = CAShapeLayer()
            layer.frame = root.bounds
            layer.path = path
            layer.strokeColor = color
            layer.fillColor = nil
            layer.lineWidth = lineWidth
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.contentsScale = root.contentsScale
            return layer
        }
    }

    private func strokes(_ path: CGPath, style: MarkStyle, delay: Double = 0) {
        for layer in outline(path, style: style, width: style.line) {
            root.addSublayer(layer)
            parts.append(.stroke(layer, delay: delay))
        }
    }

    /// A rounded ring hugging the target: a capsule round a button, a soft rectangle
    /// round anything bigger. Starts at the top-left and goes clockwise, like a pen.
    private func ring(around rect: CGRect, style: MarkStyle) {
        let ring = rect.insetBy(dx: -6, dy: -5)
        let radius = min(min(ring.width, ring.height) / 2, 16)
        strokes(Self.roundedRect(ring, radius: radius), style: style)
    }

    private func underline(_ rect: CGRect, style: MarkStyle) {
        let path = CGMutablePath()
        let y = rect.minY - 4
        path.move(to: CGPoint(x: rect.minX, y: y))
        path.addLine(to: CGPoint(x: rect.maxX, y: y))
        strokes(path, style: style)
    }

    private func wash(_ rect: CGRect, style: MarkStyle) {
        let layer = CAShapeLayer()
        let area = rect.insetBy(dx: -4, dy: -3)
        layer.frame = area
        layer.path = CGPath(
            roundedRect: CGRect(origin: .zero, size: area.size), cornerWidth: 6, cornerHeight: 6, transform: nil)
        layer.fillColor = style.wash
        layer.contentsScale = root.contentsScale
        root.addSublayer(layer)
        parts.append(.grow(layer, delay: 0))
    }

    /// A short ruled pointer, coming in from clear space and stopping just short of the
    /// target (`ArrowGeometry`). Not the dot-and-dash: stood on end, that's Morse's "!".
    private func pointer(at rect: CGRect, in bounds: CGRect, avoid: [CGRect], style: MarkStyle) {
        let plan = ArrowGeometry.plan(to: rect, length: 30, avoid: avoid, bounds: bounds)
        let (tip, tail, out) = (plan.tip, plan.tail, plan.out)
        let path = CGMutablePath()
        path.move(to: tail)
        path.addLine(to: tip)
        path.addPath(Self.head(at: tip, out: out, length: 10))
        let container = CALayer()
        container.frame = root.bounds
        for layer in outline(path, style: style, width: style.line + 1) {
            container.addSublayer(layer)
        }
        root.addSublayer(container)
        let slide = CGVector(dx: out.dx * MarkMotion.slide, dy: out.dy * MarkMotion.slide)
        parts.append(.slide(container, by: slide, delay: 0))
    }

    /// A chevron at `tip`, opening back along `out`.
    static func head(at tip: CGPoint, out: CGVector, length: CGFloat) -> CGPath {
        let angle = atan2(-out.dy, -out.dx)
        let head = CGMutablePath()
        head.move(to: CGPoint(x: tip.x - length * cos(angle - 0.6), y: tip.y - length * sin(angle - 0.6)))
        head.addLine(to: tip)
        head.addLine(to: CGPoint(x: tip.x - length * cos(angle + 0.6), y: tip.y - length * sin(angle + 0.6)))
        return head
    }

    /// A ruled arrow from a capsule with the words (or from empty space) to the target.
    private func arrow(
        to rect: CGRect, text: String?, in bounds: CGRect, avoid: [CGRect], style: MarkStyle, scale: CGFloat
    ) {
        let capsule = text.map { Self.capsule($0, style: style, scale: scale) }
        let plan = ArrowGeometry.plan(
            to: rect, length: 96, capsule: capsule?.bounds.size, avoid: avoid, bounds: bounds)
        let (tip, start, out) = (plan.tip, plan.tail, plan.out)
        let shaft = CGMutablePath()
        shaft.move(to: start)
        shaft.addLine(to: tip)
        strokes(shaft, style: style)
        strokes(Self.head(at: tip, out: out, length: 11), style: style, delay: MarkMotion.headDelay)
        if let capsule, let box = plan.capsule {
            capsule.position = Self.inside(CGPoint(x: box.midX, y: box.midY), size: box.size, bounds: bounds)
            root.insertSublayer(capsule, at: 0)
            parts.insert(.grow(capsule, delay: 0), at: 0)
        }
    }

    /// The words in the pill's capsule beside the target, on the side with room: right,
    /// left, below or above.
    private func label(
        _ text: String, beside rect: CGRect, in bounds: CGRect, avoid: [CGRect], style: MarkStyle, scale: CGFloat
    ) {
        let capsule = Self.capsule(text, style: style, scale: scale)
        let size = capsule.bounds.size
        let box = ArrowGeometry.label(size, beside: rect, avoid: avoid, bounds: bounds)
        capsule.position = Self.inside(CGPoint(x: box.midX, y: box.midY), size: size, bounds: bounds)
        root.addSublayer(capsule)
        parts.append(.grow(capsule, delay: 0))
    }

    // MARK: - Geometry

    /// A centre moved so a box of `size` stays 8 pt inside `bounds`.
    static func inside(_ center: CGPoint, size: CGSize, bounds: CGRect) -> CGPoint {
        let margin: CGFloat = 8
        return CGPoint(
            x: min(max(center.x, bounds.minX + margin + size.width / 2), bounds.maxX - margin - size.width / 2),
            y: min(max(center.y, bounds.minY + margin + size.height / 2), bounds.maxY - margin - size.height / 2))
    }

    /// A rounded rectangle traced from its top-left corner, clockwise on screen.
    static func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let r = min(radius, rect.width / 2, rect.height / 2)
        path.move(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(
            tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY),
            radius: r)
        path.addArc(
            tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.minY),
            radius: r)
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY),
            radius: r)
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY),
            radius: r)
        path.closeSubpath()
        return path
    }

    /// The pill's dark capsule with white words.
    static func capsule(_ text: String, style: MarkStyle, scale: CGFloat) -> CALayer {
        let font = MorseTypeface.font(size: style.fontSize, weight: .semibold)
        let words = NSAttributedString(
            string: text, attributes: [.font: font, .foregroundColor: NSColor(cgColor: style.words) ?? .white])
        let textSize = words.size()
        let height = ceil(textSize.height) + 12
        let width = ceil(textSize.width) + 24
        let capsule = CALayer()
        capsule.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        capsule.backgroundColor = style.capsule
        capsule.cornerRadius = height / 2
        capsule.shadowColor = CGColor(gray: 0, alpha: 1)
        capsule.shadowOpacity = 0.25
        capsule.shadowRadius = 6
        capsule.shadowOffset = CGSize(width: 0, height: -3)
        capsule.contentsScale = scale
        let label = CATextLayer()
        label.string = words
        label.frame = CGRect(
            x: 12, y: (height - ceil(textSize.height)) / 2, width: ceil(textSize.width) + 1,
            height: ceil(textSize.height))
        label.contentsScale = scale
        capsule.addSublayer(label)
        return capsule
    }
}
