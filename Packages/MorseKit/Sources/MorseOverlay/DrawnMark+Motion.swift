import AppKit
import MorseCore
import QuartzCore

extension DrawnMark {
    /// Every part's values at `time` seconds after the mark started entering, or after it
    /// started leaving (`leaving`). For the film; the live overlay animates the same.
    public func pose(at time: Double, leaving: Bool = false, reduceMotion: Bool = false) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let t = (time - Self.reachDelay) / MarkMotion.appear.duration
        var progress = leaving || reduceMotion ? 1 : MarkMotion.appear.curve.value(at: t)
        if leaving, !reduceMotion, companion?.plan.tool == .compact {
            progress = 1 - MarkMotion.leave.curve.value(at: time / MarkMotion.leave.duration)
        }
        if let path = companion?.contour(progress) {
            (companion?.tool as? CAShapeLayer)?.path = path
        }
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
    func animateIn(reduceMotion: Bool, from origin: CGPoint? = nil) {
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
        let travel = companion?.arrive(from: origin, at: now) ?? 0
        if let companion, let dot = companion.contour(0), let end = companion.contour(1) {
            let begin = now + travel + Self.reachDelay
            companion.tool.add(
                Self.animation("path", from: dot, to: end, MarkMotion.appear, at: begin), forKey: "reach")
        }
        for part in parts {
            let timing = Self.timing(of: part)
            let begin = now + travel + Self.delay(of: part)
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
                if travel > 0 && layer === companion?.face.superlayer { continue }
                layer.add(Self.animation("opacity", from: 0, to: 1, timing, at: begin), forKey: "in")
                let move = Self.animation(
                    "transform.translation", from: NSValue(size: CGSize(width: by.dx, height: by.dy)),
                    to: NSValue(size: .zero), timing, at: begin)
                layer.add(move, forKey: "slide")
            }
        }
    }

    // Give the dot a moment to arrive before it points.
    private static let reachDelay = 0.10

    static func reach(_ finger: CAShapeLayer, at begin: CFTimeInterval) {
        finger.add(
            animation(
                "path", from: CursorArt.finger(0), to: CursorArt.finger(1),
                MarkMotion.appear, at: begin), forKey: "reach")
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
            if let companion, companion.plan.tool == .compact, let body = companion.face as? CAShapeLayer,
                let shown = body.presentation()?.path ?? body.path, let dot = companion.contour(0)
            {
                body.removeAnimation(forKey: "reach")
                body.path = dot
                body.add(Self.animation("path", from: shown, to: dot, timing, at: 0), forKey: "fold")
            }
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
