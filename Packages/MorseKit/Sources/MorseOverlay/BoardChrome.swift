import AppKit

/// What the board draws on its glass, the same as the canvas page's CSS (docs/design/board.md):
/// the dot grid, the title with a dot of ink above the frame, the frame, and Morse's cursor.
@MainActor
struct BoardChrome {
    let style: BoardStyle
    let ctx: CGContext

    /// `panel`: the glass, in a flipped context.
    func draw(panel: CGRect, title: String) {
        grid(panel)
        let mark = CGRect(
            x: panel.minX + BoardStyle.margin + 1, y: panel.minY + BoardStyle.titleY + 5, width: 7, height: 7)
        ctx.setFillColor(style.theme.accent.cg)
        ctx.fillEllipse(in: mark)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: BoardStyle.font(12, .semibold),
            .foregroundColor: NSColor(cgColor: style.theme.fg.cg) ?? .labelColor,
        ]
        // A white window can brighten dark glass behind the title. Keep the
        // contrast at the letter edges so the glass itself stays untinted.
        if style.theme.dark {
            let shadow = NSShadow()
            shadow.shadowOffset = .zero
            shadow.shadowBlurRadius = 2
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.8)
            attributes[.shadow] = shadow
        }
        let words = NSAttributedString(string: title, attributes: attributes)
        words.draw(
            with: CGRect(
                x: mark.maxX + 7, y: panel.minY + BoardStyle.titleY, width: panel.width - 2 * BoardStyle.margin - 14,
                height: 18), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        frame(BoardStyle.frame(in: panel))
    }

    /// The canvas's dots, every `gridStep`, inside the panel's corners.
    private func grid(_ panel: CGRect) {
        ctx.saveGState()
        ctx.addPath(
            CGPath(roundedRect: panel, cornerWidth: BoardStyle.corner, cornerHeight: BoardStyle.corner, transform: nil))
        ctx.clip()
        ctx.setFillColor(style.theme.dot.cg)
        let step = BoardStyle.gridStep
        var y = panel.minY + step / 2
        while y < panel.maxY {
            var x = panel.minX + step / 2
            while x < panel.maxX {
                ctx.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                x += step
            }
            y += step
        }
        ctx.restoreGState()
    }

    private func frame(_ rect: CGRect) {
        let path = CGPath(
            roundedRect: rect, cornerWidth: BoardStyle.frameCorner, cornerHeight: BoardStyle.frameCorner, transform: nil
        )
        let dark = style.theme.dark
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: CGColor(gray: 0, alpha: dark ? 0.32 : 0.1))
        ctx.addPath(path)
        ctx.setFillColor(style.theme.card.cg)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor(dark ? CGColor(gray: 1, alpha: 0.08) : CGColor(gray: 0, alpha: 0.07))
        ctx.setLineWidth(1)
        ctx.strokePath()
    }

    /// Morse's cursor, its tip at `tip`: an arrow in ink with a light edge.
    func cursor(at tip: CGPoint) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: tip.x, y: tip.y))
        path.addLine(to: CGPoint(x: tip.x + 14.3, y: tip.y + 7.4))
        path.addLine(to: CGPoint(x: tip.x + 7.7, y: tip.y + 8.9))
        path.addLine(to: CGPoint(x: tip.x + 4.8, y: tip.y + 15.5))
        path.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: CGColor(gray: 0, alpha: 0.25))
        ctx.addPath(path)
        ctx.setFillColor(style.theme.accent.cg)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor(.white)
        ctx.setLineWidth(1.3)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }
}
