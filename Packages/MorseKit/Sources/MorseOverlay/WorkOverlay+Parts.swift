import AppKit

/// The lit window's parts and Drive's takeover, drawn by `WorkOverlay`.
extension WorkOverlay {
    /// The parts of one lit window: drawn once, moved when the window moves.
    @MainActor final class Lit {
        let display: Display
        let light = CALayer()
        /// A warm shape the size of the window and its edge, masked away: only its blurred
        /// shadow shows, outside the window. Drawn once and cached, never animated.
        let glow = CAShapeLayer()
        let halo = CAShapeLayer()
        let edge = CAShapeLayer()
        let tab: CALayer
        let cursor: CompanionCursor
        /// Clips the light and the cursor to what other windows leave visible.
        let mask = CAShapeLayer()
        /// Holds the cursor and its click rings, clipped like the window under them.
        let cursorHost = CALayer()
        let cursorMask = CAShapeLayer()
        var shown: TrackedWindow?
        /// The password fields the light was last checked against.
        var secrets: [CGRect] = []
        var edgeAllowed = true

        init(display: Display, style: MarkStyle, plain: Bool) {
            self.display = display
            tab = WorkOverlay.tab(style: style, scale: display.scale)
            cursor = CompanionCursor(style: style, scale: display.scale)
            for layer in [light, glow, halo, edge, tab, mask, cursorHost, cursorMask, cursor.root] as [CALayer] {
                layer.actions = CompanionCursor.still
                layer.contentsScale = display.scale
            }
            glow.fillColor = style.ink
            glow.shadowColor = style.glow.copy(alpha: 1)
            glow.shadowOpacity = Float(style.glow.alpha)
            glow.shadowRadius = 17
            glow.shadowOffset = .zero
            glow.shouldRasterize = true
            glow.rasterizationScale = display.scale
            glow.mask = CAShapeLayer()
            glow.mask?.actions = CompanionCursor.still
            (glow.mask as? CAShapeLayer)?.fillRule = .evenOdd
            glow.isHidden = plain
            halo.fillColor = nil
            halo.strokeColor = plain ? style.halo.copy(alpha: 1) : style.halo
            halo.lineWidth = WorkArea.halo
            edge.fillColor = nil
            edge.strokeColor = style.ink
            edge.lineWidth = WorkArea.line
            for layer in [glow, halo, edge, tab] { light.addSublayer(layer) }
            light.mask = mask
            cursorHost.mask = cursorMask
            cursorHost.addSublayer(cursor.root)
            light.opacity = 0
        }
    }

    /// The dark capsule above the window: the face, "Morse is working here", and quietly how
    /// to stop.
    static func tab(style: MarkStyle, scale: CGFloat) -> CALayer {
        let tab = CALayer()
        let height = WorkArea.tabHeight
        let words = NSMutableAttributedString(
            string: "Morse is working here",
            attributes: [
                .font: MorseTypeface.font(size: 12, weight: .semibold),
                .foregroundColor: NSColor(cgColor: style.words) ?? .white,
            ])
        words.append(
            NSAttributedString(
                string: "  ·  esc esc to stop",
                attributes: [
                    .font: MorseTypeface.font(size: 12, weight: .regular),
                    .foregroundColor: NSColor(cgColor: style.quietWords) ?? .white,
                ]))
        let size = words.size()
        let faceWidth: CGFloat = 27 * 0.75
        let width = ceil(8 + faceWidth + 7 + size.width + 12)
        tab.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        tab.backgroundColor = style.capsule
        tab.cornerRadius = height / 2
        tab.borderColor = style.halo
        tab.borderWidth = 1
        let art = CursorArt(
            plan: CursorPlan(
                tool: .compact, tip: .zero, hand: .zero, face: CGPoint(x: 8 + faceWidth / 2, y: height / 2),
                out: CGVector(dx: 0, dy: 0)), style: style, scale: scale)
        let face = art.face()
        face.setAffineTransform(CGAffineTransform(scaleX: 0.75, y: 0.75))
        tab.addSublayer(face)
        let label = CATextLayer()
        label.string = words
        label.contentsScale = scale
        label.frame = CGRect(
            x: 8 + faceWidth + 7, y: (height - ceil(size.height)) / 2, width: ceil(size.width) + 1,
            height: ceil(size.height))
        tab.addSublayer(label)
        return tab
    }

    // MARK: - Drive: the takeover

    func showTakeover() {
        let plain = plainLook()
        for display in displays() {
            guard let host = host(for: display) else { continue }
            let layer = Self.takeover(
                in: CGRect(origin: .zero, size: display.frame.size), style: style, scale: display.scale, plain: plain)
            host.addSublayer(layer)
            drive[display.frame] = layer
            Self.appear(layer, reduced: reduceMotion())
        }
    }

    /// The warm edge round the whole display with a still glow falling inwards, and a dim
    /// layer (empty until Morse's window is known).
    static func takeover(in bounds: CGRect, style: MarkStyle, scale: CGFloat, plain: Bool) -> CALayer {
        let root = CALayer()
        root.frame = bounds
        let dim = CAShapeLayer()
        dim.name = "dim"
        dim.fillColor = style.dim
        dim.fillRule = .evenOdd
        root.addSublayer(dim)
        if !plain {
            let glow = CAShapeLayer()
            let ring = CGMutablePath()
            ring.addRect(bounds.insetBy(dx: -80, dy: -80))
            ring.addRect(bounds)
            glow.path = ring
            glow.fillRule = .evenOdd
            glow.fillColor = style.ink
            glow.shadowColor = style.ink
            glow.shadowOpacity = 0.45
            glow.shadowRadius = 35
            glow.shadowOffset = .zero
            glow.shouldRasterize = true
            glow.rasterizationScale = scale
            root.addSublayer(glow)
        }
        let edge = CAShapeLayer()
        edge.path = CGPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5), transform: nil)
        edge.fillColor = nil
        edge.strokeColor = style.ink
        edge.lineWidth = 3
        root.addSublayer(edge)
        for layer in [root, dim, edge] as [CALayer] {
            layer.actions = CompanionCursor.still
            layer.contentsScale = scale
        }
        return root
    }

    /// Other windows dim: everything on the displays but the window Morse works in.
    func dimAround(_ window: CGRect) {
        let all = displays()
        for display in all {
            guard let dim = drive[display.frame]?.sublayers?.first(where: { $0.name == "dim" }) as? CAShapeLayer
            else { continue }
            let bounds = CGRect(origin: .zero, size: display.frame.size)
            let hole = ScreenGeometry.local(window, on: display, displays: all)
            let path = CGMutablePath()
            path.addRect(bounds)
            if hole.intersects(bounds) { path.addPath(DrawnMark.roundedRect(hole, radius: WorkArea.corner)) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dim.path = path
            CATransaction.commit()
        }
    }
}
