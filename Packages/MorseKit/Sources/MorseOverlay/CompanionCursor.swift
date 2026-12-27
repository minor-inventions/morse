import AppKit

/// The companion cursor's layers: a small dark point with Morse's face (`CursorArt.face()`)
/// riding beside it. The eyes say what Morse is doing (`CompanionPlan.Gaze`). Every move is
/// one Core Animation transaction that the step never waits for.
@MainActor
final class CompanionCursor {
    /// At the tip. Its sublayers are placed from there.
    let root = CALayer()
    let pointer: CAShapeLayer
    let face: CALayer
    private(set) var plan: CompanionPlan?
    private(set) var gaze: CompanionPlan.Gaze = .ahead
    private let style: MarkStyle
    private let scale: CGFloat
    private let rest: [CGPoint]

    init(style: MarkStyle, scale: CGFloat) {
        self.style = style
        self.scale = scale
        let art = CursorArt(
            plan: CursorPlan(tool: .compact, tip: .zero, hand: .zero, face: .zero, out: CGVector(dx: 0, dy: 0)),
            style: style, scale: scale)
        face = art.face()
        rest = face.sublayers?.map(\.position) ?? []
        pointer = CAShapeLayer()
        pointer.path = Self.point
        pointer.fillColor = style.capsule
        pointer.strokeColor = style.words
        pointer.lineWidth = 1.4
        pointer.lineJoin = .round
        pointer.contentsScale = scale
        root.addSublayer(pointer)
        root.addSublayer(face)
        // Every change below is an explicit animation, or none: no implicit fades.
        for layer in [root, pointer, face] + (face.sublayers ?? []) { layer.actions = Self.still }
        root.opacity = 0
    }

    nonisolated(unsafe) static let still: [String: any CAAction] = [
        "position": NSNull(), "opacity": NSNull(), "transform": NSNull(), "bounds": NSNull(), "hidden": NSNull(),
        "path": NSNull(),
    ]

    /// The point, tip at the origin, its round end towards a face below-right. The mockup's
    /// path: a short wedge into a circle of 5.2.
    static let point: CGPath = {
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: 9.6, y: -3.4))
        let centre = CGPoint(x: 8.48, y: -8.48)
        path.addArc(
            center: centre, radius: 5.2, startAngle: atan2(-3.4 - centre.y, 9.6 - centre.x),
            endAngle: atan2(-9.6 - centre.y, 3.4 - centre.x), clockwise: true)
        path.closeSubpath()
        return path
    }()

    /// Arrive at `plan`: travel there in under 300 ms with the eyes leading, then settle into
    /// `gaze`. The first arrival fades in where it lands. Reduce Motion fades, never moves.
    /// `jump` moves it with its window: no travel, no fade, the eyes as they were.
    func go(to plan: CompanionPlan, gaze: CompanionPlan.Gaze, reduced: Bool, jump: Bool = false) {
        if jump, self.plan != nil, root.opacity > 0 {
            self.plan = plan
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            root.removeAnimation(forKey: "travel")
            root.position = plan.tip
            pointer.setAffineTransform(CGAffineTransform(scaleX: plan.side.dx, y: -plan.side.dy))
            face.position = CGPoint(x: plan.side.dx * CompanionPlan.reach.dx, y: plan.side.dy * CompanionPlan.reach.dy)
            CATransaction.commit()
            return
        }
        let from = self.plan?.tip
        let first = from == nil || root.opacity == 0
        self.plan = plan
        let travel = first || reduced ? 0 : CompanionPlan.travel(from: from!, to: plan.tip)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.position = plan.tip
        pointer.setAffineTransform(CGAffineTransform(scaleX: plan.side.dx, y: -plan.side.dy))
        face.position = CGPoint(x: plan.side.dx * CompanionPlan.reach.dx, y: plan.side.dy * CompanionPlan.reach.dy)
        CATransaction.commit()
        if first || reduced && from != plan.tip {
            root.opacity = 1
            appear(reduced: reduced)
        } else if travel > 0, let from {
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = root.presentation()?.position ?? from
            move.toValue = plan.tip
            move.duration = travel
            move.timingFunction = MarkMotion.appear.curve.mediaTiming
            root.add(move, forKey: "travel")
            look(.lead(CGVector(dx: plan.tip.x - from.x, dy: plan.tip.y - from.y)), reduced: false, quick: true)
        }
        look(gaze, reduced: reduced, after: travel)
    }

    private func appear(reduced: Bool) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = reduced ? MarkMotion.reducedIn.duration : MarkMotion.appear.duration
        root.add(fade, forKey: "appear")
        guard !reduced else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = MarkMotion.startScale
        grow.toValue = 1
        grow.duration = MarkMotion.appear.duration
        grow.timingFunction = MarkMotion.appear.curve.mediaTiming
        root.add(grow, forKey: "grow")
    }

    /// The eyes turn to `gaze`, `after` a travel, in 200 ms (a quick lead in 80).
    func look(_ gaze: CompanionPlan.Gaze, reduced: Bool, after delay: Double = 0, quick: Bool = false) {
        if !quick { self.gaze = gaze }
        let shift = CompanionPlan.eyes(gaze)
        for (eye, home) in zip(face.sublayers ?? [], rest) {
            let target = CGPoint(x: home.x + shift.dx, y: home.y + shift.dy)
            let start = eye.presentation()?.position ?? eye.position
            eye.position = target
            guard !reduced, start != target else { continue }
            let turn = CABasicAnimation(keyPath: "position")
            turn.fromValue = start
            turn.toValue = target
            turn.duration = quick ? 0.08 : CompanionMotion.look
            turn.beginTime = CACurrentMediaTime() + delay
            turn.fillMode = .backwards
            turn.timingFunction = MarkMotion.appear.curve.mediaTiming
            eye.add(turn, forKey: quick ? "lead" : "look")
        }
    }

    /// One nod as it clicks, `after` it arrives.
    func nod(after delay: Double) {
        let nod = CAKeyframeAnimation(keyPath: "transform.scale")
        nod.values = [1, CompanionMotion.nodScale, 1]
        nod.keyTimes = [0, 0.4, 1]
        nod.duration = CompanionMotion.nod
        nod.beginTime = CACurrentMediaTime() + delay
        nod.timingFunctions = [.init(name: .easeOut), .init(name: .easeInEaseOut)]
        root.add(nod, forKey: "nod")
    }

    /// One blink: the run is done.
    func blink() {
        for eye in face.sublayers ?? [] {
            let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
            blink.values = [1, 0.18, 1]
            blink.keyTimes = [0, 0.45, 1]
            blink.duration = CompanionMotion.blink
            eye.add(blink, forKey: "blink")
        }
    }

    /// The warm ring from a click's exact point, on `host`. Reduce Motion fades a still ring.
    static func ripple(
        at point: CGPoint, on host: CALayer, style: MarkStyle, scale: CGFloat, reduced: Bool, after delay: Double
    ) {
        let ring = Self.ring(at: point, style: style, scale: scale)
        ring.opacity = 0
        host.addSublayer(ring)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        if reduced {
            ring.setAffineTransform(CGAffineTransform(scaleX: 0.65, y: 0.65))
            group.animations = [fade]
        } else {
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.3
            grow.toValue = 1.2
            group.animations = [grow, fade]
        }
        group.duration = CompanionMotion.ripple
        group.beginTime = CACurrentMediaTime() + delay
        group.fillMode = .backwards
        group.timingFunction = MarkMotion.appear.curve.mediaTiming
        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.add(group, forKey: "ripple")
        CATransaction.commit()
    }

    /// The click's ring, 40 pt across at full size: warm, on a pale edge.
    static func ring(at point: CGPoint, style: MarkStyle, scale: CGFloat) -> CALayer {
        let ring = CALayer()
        ring.actions = still
        ring.position = point
        for (color, width) in [(style.halo, 2.5 + 2 * 1.5), (style.ink, 2.5)] {
            let stroke = CAShapeLayer()
            stroke.path = CGPath(ellipseIn: CGRect(x: -20, y: -20, width: 40, height: 40), transform: nil)
            stroke.fillColor = nil
            stroke.strokeColor = color
            stroke.lineWidth = width
            stroke.contentsScale = scale
            ring.addSublayer(stroke)
        }
        return ring
    }

    /// Fades where it is, quicker than it came.
    func fade(reduced: Bool, after delay: Double = 0, then done: @escaping @MainActor () -> Void) {
        let leave = CABasicAnimation(keyPath: "opacity")
        leave.fromValue = root.presentation()?.opacity ?? root.opacity
        leave.toValue = 0
        leave.duration = reduced ? MarkMotion.reducedOut.duration : MarkMotion.leave.duration
        leave.beginTime = CACurrentMediaTime() + delay
        leave.fillMode = .backwards
        root.opacity = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        root.add(leave, forKey: "leave")
        CATransaction.commit()
        plan = nil
    }

    /// Out of sight at once (a password came up, the spot went under another window), ready
    /// to fade in again where it next lands.
    func hide() {
        root.removeAllAnimations()
        root.opacity = 0
        plan = nil
    }
}
