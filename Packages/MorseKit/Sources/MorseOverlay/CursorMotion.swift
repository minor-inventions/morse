import AppKit

/// One shot per gesture. The tool stays anchored to the real target even when
/// the face leans in. Nothing in the input path waits for an animation.
@MainActor
struct CursorMotion {
    let face: CALayer
    let tool: CALayer
    let plan: CursorPlan

    /// Only the hand and compact pointer grow out of the dot.
    func contour(_ progress: CGFloat) -> CGPath? {
        switch plan.tool {
        case .hand: CursorArt.finger(progress)
        case .compact: CursorArt.compact(progress, out: plan.out)
        default: nil
        }
    }

    var center: CGPoint {
        let position = face.presentation()?.position ?? face.position
        let shift = face.superlayer?.presentation()?.transform ?? CATransform3DIdentity
        return CGPoint(x: position.x + shift.m41, y: position.y + shift.m42)
    }

    /// The eyes move first. On a short handoff, carry the face from its actual
    /// on-screen position and unfold the next tool as the face lands.
    func arrive(from origin: CGPoint?, at now: Double) -> Double {
        let end = face.position
        let start = origin ?? end
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = hypot(dx, dy)
        let flying = (1...480).contains(distance)
        let flight = flying ? min(0.30, 0.16 + distance / 2400) : 0
        if flying {
            let bow = min(13, distance * 0.12, max(0, (face.superlayer?.bounds.maxY ?? 0) - max(start.y, end.y) - 15))
            let middle = CGPoint(x: start.x + dx * 0.55, y: start.y + dy * 0.55 + bow)
            let path = [start, start, middle, end]
            frames(face, "position", path, [0, 0.12, 0.56, 1], flight, now)
            if plan.tool != .compact {
                // Carry a dot until the destination tool unfolds. No second face.
                let dot = CAShapeLayer()
                dot.path = CursorArt.finger(0)
                dot.fillColor = (face as? CAShapeLayer)?.fillColor
                dot.strokeColor = (face as? CAShapeLayer)?.strokeColor
                dot.opacity = 0
                dot.contentsScale = face.contentsScale
                face.superlayer?.addSublayer(dot)
                let trail = path.map { CGPoint(x: $0.x - 24 * plan.out.dx, y: $0.y - 22 * plan.out.dy) }
                frames(dot, "position", trail, [0, 0.12, 0.56, 1], flight, now)
                dot.position = trail[3]
                frames(
                    dot, "opacity", [0, 1, 1, 0], [0, 0.13, 0.74, 1], flight + (plan.tool == .lens ? 0.035 : 0.10), now)
            }
        }
        let gaze = flying ? CGVector(dx: dx / distance, dy: dy / distance) : .zero
        let look: CGFloat = plan.tool == .compact ? 0.75 : 2
        for eye in face.sublayers ?? [] {
            let neutral = CGPoint(x: eye.position.x + look * plan.out.dx, y: 0)
            let lead = CGPoint(x: neutral.x + gaze.dx * look, y: gaze.dy * look * 0.75)
            frames(eye, "position", [neutral, lead, eye.position], [0, 0.28, 1], flight + 0.12, now)
        }
        settle(at: now, depth: 0.065, flight: flight, horizontal: abs(dx) > abs(dy))
        if plan.tool == .laser {
            frames(tool, "transform.scale.x", [0.67, 1], [0, 1], 0.14, now + flight + 0.035)
            frames(tool, "transform.scale.y", [1.5, 1], [0, 1], 0.14, now + flight + 0.035)
        }
        if plan.tool == .lens {
            frames(tool, "transform.scale", [0.84, 1.025, 1], [0, 0.72, 1], 0.24, now + flight + 0.035)
        }
        return flight
    }

    func react(to gesture: DriveCursor.Gesture) {
        let now = CACurrentMediaTime()
        switch gesture {
        case .tap:
            settle(at: now, depth: 0.10)
            let point = CGPoint(x: -2 * plan.out.dx, y: -2 * plan.out.dy)
            frames(tool, "position", [CGPoint.zero, point, CGPoint.zero], [0, 0.42, 1], 0.20, now)
        case .drag:
            // Lean towards the load. Continue moving the parent layer at the
            // posted coordinates without restarting the lean on every sample.
            let rest = face.position
            let tug = CGPoint(x: rest.x - 3 * plan.out.dx, y: rest.y - 3 * plan.out.dy)
            frames(face, "position", [rest, tug, tug, rest], [0, 0.3, 0.75, 1], 0.32, now)
        case .drop:
            let rest = face.position
            let lift = CGPoint(x: rest.x, y: rest.y + 4)
            frames(face, "position", [center, lift, rest], [0, 0.48, 1], 0.24, now)
            settle(at: now, depth: 0.12)
            for eye in face.sublayers ?? [] {
                let forward = CGPoint(x: eye.position.x + 2 * plan.out.dx, y: 0)
                frames(eye, "position", [eye.position, forward, forward, eye.position], [0, 0.34, 0.86, 1], 0.36, now)
                frames(eye, "transform.scale.y", [1, 0.18, 1], [0, 0.45, 1], 0.10, now + 0.045)
            }
        }
    }

    private func settle(at start: Double, depth: Double, flight: Double = 0, horizontal: Bool = false) {
        let duration = flight + 0.23
        var times = [0.0, flight + 0.06, flight + 0.14, duration]
        var x = [1, 1 + depth * 0.65, 1 - depth * 0.25, 1]
        var y = [1, 1 - depth, 1 + depth * 0.4, 1]
        if flight > 0 {
            times.insert(flight * 0.55, at: 1)
            x.insert(horizontal ? 1.09 : 0.94, at: 1)
            y.insert(horizontal ? 0.94 : 1.09, at: 1)
        }
        let keys = times.map { NSNumber(value: $0 / duration) }
        frames(face, "transform.scale.x", x, keys, duration, start)
        frames(face, "transform.scale.y", y, keys, duration, start)
    }

    private func frames(
        _ layer: CALayer, _ key: String, _ values: [Any], _ times: [NSNumber], _ duration: Double, _ start: Double
    ) {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.values = values
        animation.keyTimes = times
        animation.duration = duration
        animation.beginTime = start
        animation.fillMode = .backwards
        animation.timingFunctions = Array(
            repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: times.count - 1)
        if key == "position" && times.count == 4 {
            animation.timingFunctions = [.init(name: .linear), .init(name: .easeIn), .init(name: .easeOut)]
        }
        layer.add(animation, forKey: key)
    }
}
