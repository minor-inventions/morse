import Foundation

/// Fit the whole picture before it starts to grow. Rectangles here are in AppKit screen points.
package enum DiagramPlacement {
    private static let gap: CGFloat = 12

    /// The highlighted button must still be clickable. Lift the strip over a
    /// low target or slide it beside a tall one, staying clear of the pill.
    static func controls(size: CGSize, in display: CGRect, avoiding mark: CGRect? = nil) -> CGRect {
        let strip = CGRect(
            x: display.midX - size.width / 2, y: display.minY + 68, width: size.width, height: size.height)
        guard let avoid = mark?.insetBy(dx: -gap, dy: -gap), avoid.intersects(strip) else { return strip }
        let above = strip.offsetBy(dx: 0, dy: avoid.maxY - strip.minY)
        if above.maxY + gap <= display.midY { return above }
        let dx = avoid.midX < display.midX ? avoid.maxX - strip.minX : avoid.minX - strip.maxX
        let beside = strip.offsetBy(dx: dx, dy: 0)
        return display.contains(beside) ? beside : strip
    }

    package static func frame(
        size: CGSize, in display: CGRect, avoiding mark: CGRect?, current: CGRect? = nil, height: CGFloat? = nil
    )
        -> CGRect
    {
        // The controls arrive after the picture. Allow for them up front so the
        // drawing doesn't jump when the last sentence finishes.
        let strip = controls(size: CGSize(width: display.width, height: 40), in: display, avoiding: mark)
        let reserved = min(display.height / 2, strip.maxY - display.minY + gap)
        let area = display.divided(atDistance: reserved, from: .minYEdge).remainder
        let center = CGPoint(x: display.midX, y: display.midY + display.height * 0.04)
        func fit(_ space: CGRect) -> CGRect {
            let scale = min(1, space.width / size.width, space.height / size.height)
            let w = size.width * scale
            let h = size.height * scale
            return CGRect(
                x: max(space.minX, min(space.maxX - w, (center.x - w / 2).rounded())),
                y: max(space.minY, min(space.maxY - h, (center.y - h / 2).rounded())),
                width: w, height: h)
        }

        // The panel grows down from its top edge. A mark below a short table
        // can overlap the unused part of its window without hiding any content.
        let keepClear = mark?.insetBy(dx: -28, dy: -28)
        if let current {
            let h = current.height * min(1, (height ?? size.height) / size.height)
            let visible = CGRect(x: current.minX, y: current.maxY - h, width: current.width, height: h)
            if area.contains(visible), keepClear?.intersects(visible) != true { return current }
        }
        let centered = fit(area)
        guard let mark, let keepClear, mark.intersects(area) else { return centered }
        if !centered.intersects(keepClear) { return centered }

        let spaces = [
            CGRect(x: keepClear.maxX, y: area.minY, width: area.maxX - keepClear.maxX, height: area.height),
            CGRect(x: area.minX, y: area.minY, width: keepClear.minX - area.minX, height: area.height),
            CGRect(x: area.minX, y: keepClear.maxY, width: area.width, height: area.maxY - keepClear.maxY),
            CGRect(x: area.minX, y: area.minY, width: area.width, height: keepClear.minY - area.minY),
        ]
        // Prefer the largest readable drawing, then the shortest move. If the target is a
        // whole document, keep the diagram readable and put it on the less obstructive side.
        let candidates = spaces.filter { $0.size.width > 0 && $0.size.height > 0 }.map(fit)
        func distance(_ rect: CGRect) -> CGFloat { hypot(rect.midX - center.x, rect.midY - center.y) }
        if let best = candidates.max(by: {
            $0.width == $1.width ? distance($0) > distance($1) : $0.width < $1.width
        }), best.width >= centered.width * 0.5 {
            return best
        }
        var edge = centered
        edge.origin.x = mark.midX <= area.midX ? area.maxX - edge.width : area.minX
        edge.origin.y = mark.midY <= area.midY ? area.maxY - edge.height : area.minY
        return edge
    }
}
