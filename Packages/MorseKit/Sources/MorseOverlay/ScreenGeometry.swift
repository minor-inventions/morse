import CoreGraphics

/// One display, as AppKit describes it.
public struct Display: Sendable, Equatable {
    /// Global points, bottom-left origin at the main display's corner (`NSScreen.frame`).
    public var frame: CGRect
    /// Pixels per point: 2 on Retina, 1 on most external displays.
    public var scale: CGFloat

    public init(frame: CGRect, scale: CGFloat) {
        self.frame = frame
        self.scale = scale
    }
}

/// Points, origins and scales across displays: the one place they're converted
/// (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md). Accessibility
/// gives frames in global points with the origin at the main display's top-left, y down;
/// AppKit's windows use the same points with the origin at its bottom-left, y up. Each
/// overlay draws in its own display's coordinates, on that display's pixel grid.
public enum ScreenGeometry {
    /// The main display: the one at the origin, else the first.
    static func main(_ displays: [Display]) -> Display? {
        displays.first { $0.frame.origin == .zero } ?? displays.first
    }

    /// An Accessibility rect (top-left origin) in AppKit's global coordinates.
    public static func appKit(_ rect: CGRect, displays: [Display]) -> CGRect {
        let height = main(displays)?.frame.height ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The display showing most of `rect` (Accessibility coordinates), or nil when it's on
    /// none of them.
    public static func display(for rect: CGRect, in displays: [Display]) -> Int? {
        let global = appKit(rect, displays: displays)
        var best: (index: Int, area: CGFloat)?
        for (index, display) in displays.enumerated() {
            let overlap = display.frame.intersection(global)
            guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { continue }
            let area = overlap.width * overlap.height
            if area > best?.area ?? 0 { best = (index, area) }
        }
        return best?.index
    }

    /// `rect` (Accessibility coordinates) in the display's own view: origin at its
    /// bottom-left, y up, edges on its pixel grid so lines stay sharp at any scale.
    public static func local(_ rect: CGRect, on display: Display, displays: [Display]) -> CGRect {
        let global = appKit(rect, displays: displays)
        let moved = global.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        let scale = max(display.scale, 1)
        func snap(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let minX = snap(moved.minX)
        let minY = snap(moved.minY)
        return CGRect(x: minX, y: minY, width: snap(moved.maxX) - minX, height: snap(moved.maxY) - minY)
    }
}
