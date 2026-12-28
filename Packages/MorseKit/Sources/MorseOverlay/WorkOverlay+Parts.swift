import AppKit

/// The lit window's parts and cursor, drawn by `WorkOverlay`.
extension WorkOverlay {
    /// The parts of one lit window: drawn once, moved when the window moves.
    @MainActor final class Lit {
        let display: Display
        let light = CALayer()
        /// A silver shape the size of the window and its edge, masked away: only its blurred
        /// shadow shows, outside the window. Drawn once and cached, never animated.
        let pixels: WindowLight?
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
            pixels = plain ? nil : WindowLight(scale: display.scale)
            tab = WorkOverlay.tab(style: style, scale: display.scale)
            cursor = CompanionCursor(style: style, scale: display.scale)
            for layer in [light, glow, halo, edge, tab, mask, cursorHost, cursorMask, cursor.root] as [CALayer] {
                layer.actions = CompanionCursor.still
                layer.contentsScale = display.scale
            }
            glow.fillColor = style.words
            glow.shadowColor = style.words
            glow.shadowOpacity = 0.68
            glow.shadowRadius = 10
            glow.shadowOffset = .zero
            glow.shouldRasterize = true
            glow.rasterizationScale = display.scale
            glow.mask = CAShapeLayer()
            glow.mask?.actions = CompanionCursor.still
            (glow.mask as? CAShapeLayer)?.fillRule = .evenOdd
            glow.isHidden = plain
            halo.fillColor = nil
            halo.strokeColor = CGColor(gray: 0.12, alpha: plain ? 1 : 0.32)
            halo.lineWidth = WorkArea.halo
            edge.fillColor = nil
            edge.strokeColor = style.words
            edge.lineWidth = WorkArea.line
            if let pixels { light.addSublayer(pixels.root) }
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
}
