import Foundation

/// Maps the frame's pixels, where the planner points, to global screen points, where input
/// goes, and back for the controls it's told about.
public struct FrameGeometry: Sendable, Equatable {
    /// The picture's size in pixels.
    public let pixels: CGSize
    /// The display it shows, in global points.
    public let display: CGRect

    public init(pixels: CGSize, display: CGRect) {
        self.pixels = pixels
        self.display = display
    }

    /// The screen point under `pixel`, or nil when it's outside the picture. The far edges are
    /// outside: they'd land on the next display.
    public func point(_ pixel: PixelPoint) -> CGPoint? {
        guard pixels.width > 0, pixels.height > 0, pixel.x >= 0, pixel.y >= 0, pixel.x < pixels.width,
            pixel.y < pixels.height
        else { return nil }
        return CGPoint(
            x: display.minX + pixel.x * display.width / pixels.width,
            y: display.minY + pixel.y * display.height / pixels.height)
    }

    /// `rect` (global points) in the picture's pixels, rounded, or nil when none of it is on
    /// this display.
    public func pixelRect(of rect: CGRect) -> CGRect? {
        let visible = rect.intersection(display)
        guard !visible.isNull, visible.width > 0, visible.height > 0, display.width > 0, display.height > 0
        else { return nil }
        let sx = pixels.width / display.width
        let sy = pixels.height / display.height
        return CGRect(
            x: ((visible.minX - display.minX) * sx).rounded(), y: ((visible.minY - display.minY) * sy).rounded(),
            width: max(1, (visible.width * sx).rounded()), height: max(1, (visible.height * sy).rounded()))
    }
}
