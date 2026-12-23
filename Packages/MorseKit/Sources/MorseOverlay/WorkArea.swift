import CoreGraphics

/// The lit window's geometry: the warm edge round the window Morse works in, the tab above
/// it, and what of them other windows leave visible. Pure, for tests: `WorkOverlay` draws it.
/// Local display points, y up, unless a name says otherwise.
public enum WorkArea {
    /// The warm line hugs the window from just outside its edge.
    public static let line: CGFloat = 2
    /// The pale edge outside the warm line, so it reads on dark windows and desktops.
    public static let halo: CGFloat = 1.5
    /// macOS rounds windows about this much; the edge follows the same curve from outside.
    public static let corner: CGFloat = 12
    /// The tab: a dark capsule this tall, this far above the window's top edge.
    public static let tabHeight: CGFloat = 26
    public static let tabGap: CGFloat = 6
    /// How close the edge or the cursor may come to a password field (`Placement.keepAway`).
    public static let keepAway = Placement.keepAway

    /// The warm line's centre: just outside the window's edge.
    public static func edge(around window: CGRect) -> CGRect {
        window.insetBy(dx: -line / 2, dy: -line / 2)
    }

    /// Where the tab of `size` sits: centred above the window's top edge, else below its
    /// bottom edge, else just inside its top edge (a window filling the screen), always on
    /// `screen` (the display less the menu bar).
    public static func tab(_ size: CGSize, for window: CGRect, on screen: CGRect) -> CGRect {
        let x = min(max(window.midX - size.width / 2, screen.minX + 8), screen.maxX - 8 - size.width)
        let above = CGRect(x: x, y: window.maxY + tabGap, width: size.width, height: size.height)
        if screen.contains(above) { return above }
        let below = CGRect(x: x, y: window.minY - tabGap - size.height, width: size.width, height: size.height)
        if screen.contains(below) { return below }
        return CGRect(
            x: x, y: min(window.maxY, screen.maxY) - tabGap - size.height, width: size.width, height: size.height)
    }

    /// What's left of `rect` once `covers` are taken away, as rectangles that don't overlap.
    public static func visible(_ rect: CGRect, minus covers: [CGRect]) -> [CGRect] {
        var pieces = [rect.standardized]
        for cover in covers.map(\.standardized) where !cover.isEmpty {
            pieces = pieces.flatMap { subtract(cover, from: $0) }
        }
        return pieces.filter { $0.width > 0.5 && $0.height > 0.5 }
    }

    /// Up to four rectangles: `piece` less `cover`.
    static func subtract(_ cover: CGRect, from piece: CGRect) -> [CGRect] {
        let cut = piece.intersection(cover)
        guard !cut.isNull, cut.width > 0, cut.height > 0 else { return [piece] }
        var rest: [CGRect] = []
        if cut.maxY < piece.maxY {
            rest.append(CGRect(x: piece.minX, y: cut.maxY, width: piece.width, height: piece.maxY - cut.maxY))
        }
        if cut.minY > piece.minY {
            rest.append(CGRect(x: piece.minX, y: piece.minY, width: piece.width, height: cut.minY - piece.minY))
        }
        if cut.minX > piece.minX {
            rest.append(CGRect(x: piece.minX, y: cut.minY, width: cut.minX - piece.minX, height: cut.height))
        }
        if cut.maxX < piece.maxX {
            rest.append(CGRect(x: cut.maxX, y: cut.minY, width: piece.maxX - cut.maxX, height: cut.height))
        }
        return rest
    }

    /// Whether the edge may be drawn: no password field within `keepAway` of the window's edge.
    /// Accessibility's coordinates or local ones, as long as both are the same.
    public static func edgeAllowed(around window: CGRect, secrets: [CGRect]) -> Bool {
        let outer = window.insetBy(dx: -keepAway, dy: -keepAway)
        let inner = window.insetBy(dx: keepAway, dy: keepAway)
        return !secrets.contains { secret in
            secret.intersects(outer) && (inner.isNull || inner.isEmpty || !inner.contains(secret))
        }
    }

    /// Whether the cursor may be drawn at `room`: nowhere near a password field.
    public static func cursorAllowed(_ room: CGRect, secrets: [CGRect]) -> Bool {
        !secrets.contains { $0.insetBy(dx: -keepAway, dy: -keepAway).intersects(room) }
    }

    /// Whether `rect` is wholly visible: not under any of `covers`.
    public static func clear(_ rect: CGRect, of covers: [CGRect]) -> Bool {
        !covers.contains { $0.intersects(rect) }
    }
}
