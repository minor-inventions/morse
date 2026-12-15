import CoreGraphics

/// Where a window opened over another one goes: centered on it, and fully on the screen that
/// one is mostly on. Settings opens this way over the main window. Frames and screens are in
/// AppKit's global coordinates (y up), as `NSWindow.frame` and `NSScreen.visibleFrame` give them.
public enum WindowCentering {
    /// The origin for a window of `size` centered on `anchor`. `screens` are the visible
    /// frames of the displays, the main display first. The window stays inside the screen
    /// `anchor` overlaps most, or the main display when `anchor` is on none. A window too
    /// big for that screen keeps its top-left corner on it, so its title bar can be reached.
    public static func origin(for size: CGSize, over anchor: CGRect, screens: [CGRect]) -> CGPoint {
        var origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.midY - size.height / 2)
        guard let area = screen(for: anchor, among: screens) else { return origin }
        origin.x = max(area.minX, min(origin.x, area.maxX - size.width))
        origin.y = min(area.maxY - size.height, max(origin.y, area.minY))
        return origin
    }

    /// The screen `frame` overlaps most; the first (main) one when it overlaps none.
    static func screen(for frame: CGRect, among screens: [CGRect]) -> CGRect? {
        let overlaps = screens.map { screen -> CGFloat in
            let shared = screen.intersection(frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        guard let most = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }), overlaps[most] > 0 else {
            return screens.first
        }
        return screens[most]
    }
}
