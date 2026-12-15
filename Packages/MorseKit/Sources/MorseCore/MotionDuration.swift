/// Morse's motion durations in seconds (ADR 0061, reviewed with `review-animations`). The
/// pill, companion, marks and board take their timings from these. Window navigation and anything a
/// key starts don't animate at all.
public enum MotionDuration {
    /// The old face in a crossfade: always quicker than the new one's entry.
    public static let swap = 0.1
    /// Something leaving.
    public static let exit = 0.15
    /// The pill growing under the pointer.
    public static let hover = 0.15
    /// Something arriving.
    public static let enter = 0.2
    /// A shape changing in place, or a stroke drawing on.
    public static let move = 0.25
    /// The pill landing after a paste, the board growing to fit.
    public static let settle = 0.3
    /// Reduce Motion: a fade in, and out.
    public static let reducedIn = 0.15
    public static let reducedOut = 0.12
}
