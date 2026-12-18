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

    /// The same contour at both ends lets Core Animation extend the dot
    /// without a cross-fade. The palm stays still as the finger reaches.
    static func finger(_ t: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -2, y: 3.46))
        path.addArc(center: .zero, radius: 4, startAngle: .pi * 2 / 3, endAngle: .pi * 1.12, clockwise: true)
        func point(_ x: CGFloat, _ y: CGFloat, to u: CGFloat, _ v: CGFloat) -> CGPoint {
            CGPoint(x: x + (u - x) * t, y: y + (v - y) * t)
        }
        path.addQuadCurve(to: point(-4, 0, to: -5, -0.18), control: point(-4, -0.75, to: -4, -0.18))
        path.addCurve(
            to: point(-3.88, 0.97, to: -7.87, 1.49),
            control1: point(-4, 0.33, to: -6.5, -0.18), control2: point(-3.96, 0.66, to: -7.87, -0.18))
        path.addCurve(
            to: point(-3.46, 2, to: -6.2, 3.16),
            control1: point(-3.8, 1.33, to: -7.87, 2.41), control2: point(-3.65, 1.67, to: -7.12, 3.16))
        path.addQuadCurve(to: CGPoint(x: -2, y: 3.46), control: point(-2.93, 2.93, to: -2.5, 3.16))
        path.closeSubpath()
        return path
    }

    func tool(lens: CALayer?) -> CALayer {
        let layer: CALayer
        switch plan.tool {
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
        if plan.tool != .lens {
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
