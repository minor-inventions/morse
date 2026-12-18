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
                cursor(.point, at: rect.insetBy(dx: -8, dy: -8), avoid: avoid, style: style)
            }
        case .underline: underline(rect, style: style)
        case .highlight:
            wash(rect, style: style)
            if let text = placed.text {
                var reading = style
                reading.fontSize = 20
                let lens = Self.capsule(text, style: reading, scale: scale)
                if lens.bounds.width <= 190 {
                    cursor(.read(lens.bounds.size), at: rect, avoid: avoid, style: style, lens: lens)
                }
            }
        case .point:
            let intent: CursorPlan.Intent = max(rect.width, rect.height) <= 16 ? .indicate : .point
            if !cursor(intent, at: rect, avoid: avoid, style: style) {
                pointer(at: rect, in: bounds, avoid: avoid, style: style)
            }
        case .arrow:
            if placed.text != nil || !cursor(.indicate, at: rect, avoid: avoid, style: style) {
                arrow(to: rect, text: placed.text, in: bounds, avoid: avoid, style: style, scale: scale)
            }
        case .label:
            if let text = placed.text {
                label(text, beside: rect, in: bounds, avoid: avoid, style: style, scale: scale)
            }
        case .clear: break
        }
    }

    // MARK: - Shapes

    @discardableResult
    private func cursor(_ intent: CursorPlan.Intent, at rect: CGRect, avoid: [CGRect], style: MarkStyle, lens: CALayer? = nil) -> Bool {
        guard let plan = CursorPlan.choose(for: rect, in: root.bounds, avoiding: avoid, intent: intent) else { return false }
        let art = CursorArt(plan: plan, style: style, scale: root.contentsScale)
        let arrival = CGVector(dx: 5 * plan.out.dx, dy: 5 * plan.out.dy)
        let face = CALayer()
        face.frame = root.bounds
        face.addSublayer(art.face())
        root.addSublayer(face)
        parts.append(.slide(face, by: arrival, delay: 0))
        let tool = CALayer()
        tool.frame = root.bounds
        tool.addSublayer(art.tool(lens: lens))
        root.addSublayer(tool)
        parts.append(.slide(tool, by: arrival, delay: 0.035))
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

    // MARK: - Motion

    /// Every part's values at `time` seconds after the mark started entering, or after it
    /// started leaving (`leaving`). For the film; the live overlay animates the same.
    public func pose(at time: Double, leaving: Bool = false, reduceMotion: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if reduceMotion {
            let timing = leaving ? MarkMotion.reducedOut : MarkMotion.reducedIn
            let p = timing.curve.value(at: time / timing.duration)
            root.opacity = Float(leaving ? 1 - p : p)
            for part in parts { Self.set(part, progress: 1) }
            return
        }
        root.opacity = 1
        for part in parts {
            if leaving {
                let p = MarkMotion.leave.curve.value(at: time / MarkMotion.leave.duration)
                Self.set(part, leaving: p)
            } else {
                let timing = Self.timing(of: part)
                let p = timing.curve.value(at: (time - Self.delay(of: part)) / timing.duration)
                Self.set(part, progress: p)
            }
        }
    }

    static func timing(of part: Part) -> MotionTiming {
        if case .stroke = part { return MarkMotion.draw }
        return MarkMotion.appear
    }

    static func delay(of part: Part) -> Double {
        switch part {
        case .stroke(_, let delay), .grow(_, let delay), .slide(_, _, let delay): delay
        }
    }

    /// Entering, `p` from 0 (not there) to 1 (in place).
    static func set(_ part: Part, progress p: Double) {
        switch part {
        case .stroke(let layer, _):
            layer.strokeStart = 0
            layer.strokeEnd = p
            layer.opacity = Float(min(1, p * 4))
        case .grow(let layer, _):
            layer.opacity = Float(p)
            let s = MarkMotion.startScale + (1 - MarkMotion.startScale) * p
            layer.transform = CATransform3DMakeScale(s, s, 1)
        case .slide(let layer, let by, _):
            layer.opacity = Float(p)
            layer.transform = CATransform3DMakeTranslation(by.dx * (1 - p), by.dy * (1 - p), 0)
        }
    }

    /// Leaving, `p` from 0 (in place) to 1 (gone): the entrance backwards.
    static func set(_ part: Part, leaving p: Double) {
        switch part {
        case .stroke(let layer, _):
            layer.strokeEnd = 1
            layer.strokeStart = p
            layer.opacity = Float(1 - p)
        case .grow, .slide: set(part, progress: 1 - p)
        }
    }

    /// The live entrance.
    func animateIn(reduceMotion: Bool) {
        let now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.opacity = 1
        for part in parts { Self.set(part, progress: 1) }
        CATransaction.commit()
        if reduceMotion {
            root.add(Self.animation("opacity", from: 0, to: 1, MarkMotion.reducedIn, at: now), forKey: "in")
            return
        }
        for part in parts {
            let timing = Self.timing(of: part)
            let begin = now + Self.delay(of: part)
            switch part {
            case .stroke(let layer, _):
                layer.add(Self.animation("strokeEnd", from: 0, to: 1, timing, at: begin), forKey: "in")
                layer.add(
                    Self.animation("opacity", from: 0, to: 1, MotionTiming(.easeOut, timing.duration / 4), at: begin),
                    forKey: "fade")
            case .grow(let layer, _):
                layer.add(Self.animation("opacity", from: 0, to: 1, timing, at: begin), forKey: "in")
                layer.add(
                    Self.animation("transform.scale", from: MarkMotion.startScale, to: 1, timing, at: begin),
                    forKey: "grow")
            case .slide(let layer, let by, _):
                layer.add(Self.animation("opacity", from: 0, to: 1, timing, at: begin), forKey: "in")
                let move = Self.animation(
                    "transform.translation", from: NSValue(size: CGSize(width: by.dx, height: by.dy)),
                    to: NSValue(size: .zero), timing, at: begin)
                layer.add(move, forKey: "slide")
            }
        }
    }

    /// The live exit; `done` runs once it's gone.
    func animateOut(reduceMotion: Bool, done: @escaping @MainActor () -> Void) {
        let timing = reduceMotion ? MarkMotion.reducedOut : MarkMotion.leave
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        CATransaction.setDisableActions(true)
        if reduceMotion {
            root.opacity = 0
            root.add(Self.animation("opacity", from: 1, to: 0, timing, at: 0), forKey: "out")
        } else {
            for part in parts {
                switch part {
                // From wherever the entrance had got to, so a quick replacement never jumps.
                case .stroke(let layer, _):
                    let drawn = layer.presentation()?.strokeEnd ?? 1
                    let shown = layer.presentation()?.opacity ?? 1
                    layer.removeAllAnimations()
                    layer.strokeEnd = drawn
                    layer.strokeStart = drawn
                    layer.opacity = 0
                    layer.add(Self.animation("strokeStart", from: 0, to: drawn, timing, at: 0), forKey: "out")
                    layer.add(Self.animation("opacity", from: shown, to: 0, timing, at: 0), forKey: "fade")
                case .grow(let layer, _), .slide(let layer, _, _):
                    let shown = layer.presentation()?.opacity ?? 1
                    let scale = layer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat ?? 1
                    layer.removeAllAnimations()
                    layer.opacity = 0
                    layer.add(Self.animation("opacity", from: shown, to: 0, timing, at: 0), forKey: "out")
                    if case .grow = part {
                        layer.transform = CATransform3DMakeScale(MarkMotion.startScale, MarkMotion.startScale, 1)
                        layer.add(
                            Self.animation("transform.scale", from: scale, to: MarkMotion.startScale, timing, at: 0),
                            forKey: "shrink")
                    }
                }
            }
        }
        CATransaction.commit()
    }

    private static func animation(_ key: String, from: Any, to: Any, _ timing: MotionTiming, at begin: CFTimeInterval)
        -> CABasicAnimation
    {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = timing.duration
        animation.timingFunction = timing.curve.mediaTiming
        if begin > 0 { animation.beginTime = begin }
        animation.fillMode = .backwards
        return animation
    }
}
