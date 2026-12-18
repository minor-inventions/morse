import QuartzCore

/// The dot becomes a tool. The face stays upright and looks along the pointer.
@MainActor
struct CursorArt {
    let plan: CursorPlan
    let style: MarkStyle
    let scale: CGFloat

    private func shape(_ path: CGPath, fill: CGColor? = nil, stroke: CGColor? = nil, width: CGFloat = 1.4)
        -> CAShapeLayer
    {
        let layer = CAShapeLayer()
        layer.path = path
        layer.fillColor = fill
        layer.strokeColor = stroke
        layer.lineWidth = width
        layer.contentsScale = scale
        layer.lineJoin = .round
        return layer
    }

    private func capsule(_ rect: CGRect) -> CGPath {
        let r = min(rect.width, rect.height) / 2
        return DrawnMark.roundedRect(rect, radius: r)
    }

    func face() -> CALayer {
        let face = shape(
            capsule(CGRect(x: -13.5, y: -10, width: 27, height: 20)), fill: style.capsule, stroke: style.words)
        face.position = plan.face
        face.setAffineTransform(CGAffineTransform(rotationAngle: -0.13 * plan.out.dx))
        for x: CGFloat in [-3.83, 3.83] {
            let eye = shape(capsule(CGRect(x: -1.325, y: -2.95, width: 2.65, height: 5.9)), fill: style.words)
            eye.position = CGPoint(x: x - 2 * plan.out.dx, y: -1.5 * plan.out.dy)
            face.addSublayer(eye)
        }
        return face
    }

    /// A round face with a soft point. Turn the contour towards the target
    /// while the eyes stay upright. Both poses use the same four cubics.
    static func compact(_ progress: CGFloat, out: CGVector) -> CGPath {
        let path = CGMutablePath()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * out.dx - y * out.dy, y: x * out.dy + y * out.dx)
        }
        let tip = -5 - (CursorPlan.compactReach - 5) * progress
        let roundness = 2.761 - 2 * progress
        path.move(to: point(0, 5))
        path.addCurve(to: point(tip, 0), control1: point(-2.761, 5), control2: point(tip, roundness))
        path.addCurve(to: point(0, -5), control1: point(tip, -roundness), control2: point(-2.761, -5))
        path.addCurve(to: point(5, 0), control1: point(2.761, -5), control2: point(5, -2.761))
        path.addCurve(to: point(0, 5), control1: point(5, 2.761), control2: point(2.761, 5))
        path.closeSubpath()
        return path
    }

    /// The same contour at both ends lets Core Animation extend the dot
    /// without a cross-fade. The palm stays still as the finger reaches.
    static func finger(_ t: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -2, y: 3.46))
        path.addArc(center: .zero, radius: 4, startAngle: .pi * 2 / 3, endAngle: .pi * 1.12, clockwise: true)
        func point(_ x: CGFloat, _ y: CGFloat, to u: CGFloat, _ v: CGFloat) -> CGPoint {
            CGPoint(x: x + (u - x) * t, y: y + (v - y) * t)
        }
        // Ease the palm into a short, round fingertip. Each side meets the
        // cap tangentially, even when the dot is only halfway unfurled.
        path.addCurve(
            to: point(-4, 0, to: -5.44, -0.90),
            control1: point(-3.91, -1, to: -3.97, -0.83), control2: point(-4, -0.5, to: -4.65, -0.90))
        path.addCurve(
            to: point(-3.88, 0.97, to: -7.62, 1.28),
            control1: point(-4, 0.33, to: -6.64, -0.90), control2: point(-3.96, 0.66, to: -7.62, 0.08))
        path.addCurve(
            to: point(-3.46, 2, to: -5.44, 3.46),
            control1: point(-3.8, 1.33, to: -7.62, 2.48), control2: point(-3.65, 1.67, to: -6.64, 3.46))
        path.addCurve(
            to: CGPoint(x: -2, y: 3.46),
            control1: point(-3.11, 2.61, to: -4.22, 3.46), control2: point(-2.61, 3.11, to: -2.91, 2.94))
        path.closeSubpath()
        return path
    }

    func tool(lens: CALayer?) -> CALayer {
        let layer: CALayer
        switch plan.tool {
        case .compact:
            layer = shape(Self.compact(1, out: plan.out), fill: style.capsule, stroke: style.words, width: 1.2)
            for x: CGFloat in [-1.75, 1.75] {
                let eye = shape(capsule(CGRect(x: -0.75, y: -1.5, width: 1.5, height: 3)), fill: style.words)
                eye.position = CGPoint(x: x - 0.75 * plan.out.dx, y: -0.75 * plan.out.dy)
                layer.addSublayer(eye)
            }
        case .hand:
            layer = shape(Self.finger(1), fill: style.capsule, stroke: style.words, width: 1.1)
        case .laser:
            layer = shape(
                capsule(CGRect(x: -6, y: -2.6, width: 12, height: 5.2)), fill: style.capsule, stroke: style.words,
                width: 1)
        case .magnet:
            let bow = CGMutablePath()
            bow.move(to: CGPoint(x: -7, y: 5))
            bow.addArc(center: .zero, radius: 5, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
            bow.addLine(to: CGPoint(x: -7, y: -5))
            layer = shape(bow, stroke: style.words, width: 7)
            layer.addSublayer(shape(bow, stroke: style.capsule, width: 5))
            let blue = CGColor(srgbRed: 0.26, green: 0.54, blue: 0.95, alpha: 1)
            for y: CGFloat in [-5, 5] {
                let end = CGRect(x: -7, y: y - 2.5, width: 3.5, height: 5)
                layer.addSublayer(shape(CGPath(rect: end, transform: nil), fill: y < 0 ? style.ink : blue))
            }
        case .lens:
            layer = lens ?? CALayer()
            let glass = CAGradientLayer()
            glass.frame = layer.bounds
            glass.cornerRadius = layer.cornerRadius
            glass.colors = [style.words, CGColor(srgbRed: 0.84, green: 0.91, blue: 0.95, alpha: 1)]
            glass.borderColor = style.capsule
            glass.borderWidth = 1.5
            layer.insertSublayer(glass, at: 0)
            let glint = CGMutablePath()
            let r = layer.cornerRadius
            glint.addArc(center: CGPoint(x: r, y: r), radius: r - 4, startAngle: 1.7, endAngle: 2.48, clockwise: false)
            let shine = shape(glint, stroke: style.words, width: 1.8)
            shine.lineCap = .round
            layer.insertSublayer(shine, at: 1)
        }
        layer.position = plan.hand
        if plan.tool != .lens && plan.tool != .compact {
            layer.setAffineTransform(CGAffineTransform(rotationAngle: atan2(plan.out.dy, plan.out.dx)))
        }
        return layer
    }

    /// The only light is at the destination. Keep the barrel unlit.
    func beam() -> (CAShapeLayer, CALayer) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: plan.hand.x - 6 * plan.out.dx, y: plan.hand.y - 6 * plan.out.dy))
        path.addLine(to: plan.tip)
        let line = shape(path, stroke: style.ink.copy(alpha: 0.78), width: 0.64)
        let spot = shape(
            CGPath(ellipseIn: CGRect(x: -1.45, y: -1.45, width: 2.9, height: 2.9), transform: nil), fill: style.ink,
            stroke: style.words, width: 0.46)
        spot.position = plan.tip
        spot.shadowColor = style.ink
        spot.shadowOpacity = 0.34
        spot.shadowOffset = .zero
        spot.shadowRadius = 2
        return (line, spot)
    }
}
