import CoreGraphics

/// The live peek's geometry and when it shows: pure, for tests; `WorkOverlay` draws it.
/// Accessibility's global points (top-left origin) for windows, local display points (y up)
/// for the card, as each name says.
public enum PeekArea {
    /// The live picture fits inside this: a fifth of a 1440 pt laptop display across, under
    /// a quarter of a 900 pt one high. Big enough to see where Morse is and what just changed,
    /// not to read fine text.
    public static let picture = CGSize(width: 288, height: 196)
    /// The card's padding round the picture, and the header's height above it.
    public static let pad: CGFloat = 6
    public static let header: CGFloat = 26
    public static let corner: CGFloat = 14
    /// From the display's usable edges: clear of the Dock and the menu bar.
    public static let margin: CGFloat = 16
    /// The face's size in the picture, whatever the picture's scale.
    public static let cursorSize: CGFloat = 0.65
    /// Below this share of the window in sight, it counts as hidden.
    public static let hiddenBelow: CGFloat = 0.5
    /// Refreshes (100 ms each) a window must stay hidden before the peek opens, and in sight
    /// before it closes: dragging a window past the target doesn't flash it.
    public static let openAfter = 2
    public static let closeAfter = 3

    /// The picture's size: the window scaled to fit `picture`, never enlarged.
    public static func view(for window: CGSize) -> CGSize {
        guard window.width > 0, window.height > 0 else { return picture }
        let scale = min(1, picture.width / window.width, picture.height / window.height)
        return CGSize(width: (window.width * scale).rounded(), height: (window.height * scale).rounded())
    }

    /// The card in the bottom-right corner of `screen` (the display less the menu bar and the
    /// Dock, local points): as far from the pill, centred at the top or bottom, as the display
    /// allows, below where notifications arrive, and last in the eye's sweep across the screen.
    public static func card(for window: CGSize, on screen: CGRect) -> CGRect {
        let view = view(for: window)
        let width = picture.width + 2 * pad
        let height = pad + header + view.height + pad
        return CGRect(x: screen.maxX - margin - width, y: screen.minY + margin, width: width, height: height)
    }

    /// Where the picture sits in a card at the origin: centred under the header.
    public static func picture(for window: CGSize, in card: CGSize) -> CGRect {
        let view = view(for: window)
        return CGRect(x: ((card.width - view.width) / 2).rounded(), y: pad, width: view.width, height: view.height)
    }

    /// Whether the user can't see Morse's work: the window is off every display (minimised
    /// or on another Space), less than half of it is in sight, or the spot the cursor is at is
    /// covered or off screen.
    public static func hidden(_ window: TrackedWindow?, cursor: CGRect?, screens: [CGRect]) -> Bool {
        guard let window else { return true }
        let area = ArrowGeometry.area(window.frame)
        guard area > 0 else { return true }
        let seen = screens.reduce(CGFloat.zero) { total, screen in
            let part = window.frame.intersection(screen)
            guard !part.isNull else { return total }
            return total + WorkArea.visible(part, minus: window.covers).reduce(0) { $0 + ArrowGeometry.area($1) }
        }
        if seen < area * hiddenBelow { return true }
        guard let cursor, !cursor.isEmpty else { return false }
        let onScreen = screens.contains { $0.contains(cursor) }
        return !onScreen || !WorkArea.clear(cursor, of: window.covers)
    }

    /// A window-local point space for the peek's cursor: origin at the window's bottom-left,
    /// y up, the window's own size.
    public static func local(_ rect: CGRect, in window: CGRect) -> CGRect {
        CGRect(x: rect.minX - window.minX, y: window.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// `rect` in window-local points, back in Accessibility's.
    public static func global(_ rect: CGRect, in window: CGRect) -> CGRect {
        CGRect(x: window.minX + rect.minX, y: window.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}
