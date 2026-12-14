import Foundation

/// Fit the whole picture before it starts to grow. Rectangles here are in AppKit screen points.
package enum DiagramPlacement {
    package static func frame(size: CGSize, in area: CGRect, avoiding mark: CGRect?, current: CGRect? = nil) -> CGRect {
        let center = CGPoint(x: area.midX, y: area.midY + area.height * 0.04)
        func fit(_ space: CGRect) -> CGRect {
            let scale = min(1, space.width / size.width, space.height / size.height)
            let w = size.width * scale
            let h = size.height * scale
            return CGRect(
                x: max(space.minX, min(space.maxX - w, (center.x - w / 2).rounded())),
                y: max(space.minY, min(space.maxY - h, (center.y - h / 2).rounded())),
                width: w, height: h)
        }

        let centered = fit(area)
        guard let mark, mark.intersects(area) else { return centered }
        let keepClear = mark.insetBy(dx: -28, dy: -28)
        if let current, area.contains(current), !keepClear.intersects(current) { return current }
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
