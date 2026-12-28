/// A cubic Bézier timing curve, as in CSS `cubic-bezier()`.
public struct MotionCurve: Hashable, Sendable {
    public let x1, y1, x2, y2: Double

    /// Strong ease-out: starts fast, so the response is seen at once. Entering and leaving.
    public static let easeOut = MotionCurve(x1: 0.23, y1: 1, x2: 0.32, y2: 1)
    /// iOS's drawer curve: a softer ease-out with a long settle. For the capsule changing
    /// shape on screen. Not a strong ease-in-out (0.77, 0, 0.175, 1): its slow start
    /// left the capsule a few frames behind the content it was making room for.
    public static let drawer = MotionCurve(x1: 0.32, y1: 0.72, x2: 0, y2: 1)
    /// Runs a little past the end and comes back, like the notch's spring. The pill opening under the pointer.
    public static let overshoot = MotionCurve(x1: 0.3, y1: 1.45, x2: 0.5, y2: 1)
    /// CSS `ease`: colour and fill changes.
    public static let ease = MotionCurve(x1: 0.25, y1: 0.1, x2: 0.25, y2: 1)
}

/// One animation: a curve and how long it takes, in seconds.
public struct MotionTiming: Hashable, Sendable {
    public let curve: MotionCurve
    public let duration: Double

    public init(_ curve: MotionCurve, _ duration: Double) {
        self.curve = curve
        self.duration = duration
    }
}
