import AppKit
import MorseCore

/// How marks look and move (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md,
/// the look picked in docs/design/marks.md). Ruled like Morse's mark (ADR 0011): straight
/// lines, round ends, rounded rings, in one warm ink with a pale edge so it reads on light
/// and dark windows. Words sit in the pill's own dark capsule (ADR 0031).
public struct MarkStyle: Sendable {
    public var ink: CGColor
    /// Drawn under every stroke, a little wider: keeps the ink visible on any background.
    public var halo: CGColor
    public var line: CGFloat
    public var haloWidth: CGFloat
    /// A highlight's fill.
    public var wash: CGColor
    /// The label capsule: the pill's solid fill, and white words.
    public var capsule: CGColor
    public var words: CGColor
    public var fontSize: CGFloat

    /// The pill's solid fill, `Look.capsule` in the app (ADR 0061): change them together.
    public static let capsule = CGColor(srgbRed: 33 / 255, green: 31 / 255, blue: 27 / 255, alpha: 1)

    /// The look Morse ships.
    public static let morse = MarkStyle(
        ink: CGColor(srgbRed: 0.94, green: 0.33, blue: 0.16, alpha: 1),
        halo: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.85),
        line: 3, haloWidth: 2.5,
        wash: CGColor(srgbRed: 0.94, green: 0.33, blue: 0.16, alpha: 0.16),
        capsule: Self.capsule, words: CGColor(gray: 1, alpha: 1), fontSize: 13)

    /// The other look drawn for the pick: the pill's dark ink.
    public static let darkInk = MarkStyle(
        ink: CGColor(gray: 0.12, alpha: 0.92),
        halo: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9),
        line: 3, haloWidth: 2.5,
        wash: CGColor(gray: 0.12, alpha: 0.12),
        capsule: Self.capsule, words: CGColor(gray: 1, alpha: 1), fontSize: 13)
}

/// The timings, in one place, checked by `MarkMotionTests`. Everything enters with the
/// strong ease-out the pill uses, under 300 ms, from 96% size at the smallest, and leaves
/// the way it came, quicker.
public enum MarkMotion {
    public typealias Curve = Pill.Curve

    /// A stroke draws on like a pen.
    public static let draw = Pill.Timing(.easeOut, MotionDuration.move)
    /// A capsule or wash fades in from 96% size; the pointer slides in its last 10 pt.
    public static let appear = Pill.Timing(.easeOut, MotionDuration.enter)
    /// An arrow's head follows its shaft by this much.
    public static let headDelay = 0.16
    /// Everything leaves along the way it came: strokes pull back, capsules shrink to 96%.
    public static let leave = Pill.Timing(.easeOut, MotionDuration.exit)
    /// With Reduce Motion: a fade, nothing drawn on or moving.
    public static let reducedIn = Pill.Timing(.ease, MotionDuration.reducedIn)
    public static let reducedOut = Pill.Timing(.ease, MotionDuration.reducedOut)
    public static let startScale: CGFloat = 0.96
    public static let slide: CGFloat = 10
    /// How long marks stay after Morse stops speaking.
    public static let linger: Duration = .seconds(3)
}

extension Pill.Curve {
    /// The curve's progress at `time` (0...1), solving x(t) = time as CSS does.
    public func value(at time: Double) -> Double {
        let x = min(max(time, 0), 1)
        func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var low = 0.0
        var high = 1.0
        var t = x
        for _ in 0..<40 {
            let guess = bezier(t, x1, x2)
            if abs(guess - x) < 1e-6 { break }
            if guess < x { low = t } else { high = t }
            t = (low + high) / 2
        }
        return bezier(t, y1, y2)
    }

    var mediaTiming: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2))
    }
}
