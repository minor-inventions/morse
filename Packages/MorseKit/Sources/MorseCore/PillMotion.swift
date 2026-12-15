import Foundation

/// How the pill moves between states (docs/design/pill-motion.md). The pill is one
/// shape: a capsule that changes its size and fill, with the content inside it fading
/// over. Plain values here; the app turns them into SwiftUI animations.
extension Pill {
    /// What the content inside the capsule is. States that share a face keep their
    /// views across the change (the voice bars don't flicker when a tap turns listening
    /// into hands-free); a new face fades in over the old one.
    public enum Face: Hashable, Sendable {
        /// The idle mark.
        case mark
        /// Hovering the idle mark: the key's name.
        case key
        /// The small lock (secure input), and hovering it: what's wrong.
        case lock, lockNote
        /// The voice bars: holding the key, hands-free or waiting for more.
        case voice
        /// The three dots: transcribing, and a slow cleanup with its model's name.
        case dots
        case speaking
        case problem, hint, download
    }

    /// What the capsule is filled with.
    public enum Surface: Hashable, Sendable {
        /// Idle: a see-through capsule around the faint mark.
        case faint
        /// The lock: light and small.
        case frosted
        /// Everything active: the dark capsule with a shadow.
        case solid
    }

    public func face(hovering: Bool) -> Face {
        switch self {
        case .idle: hovering ? .key : .mark
        case .locked: hovering ? .lockNote : .lock
        case .listening, .handsFree, .followUp: .voice
        case .working, .cleaning, .looking: .dots
        case .answering: .speaking
        case .problem: .problem
        case .hint: .hint
        case .download: .download
        }
    }

    public func surface(hovering: Bool) -> Surface {
        switch self {
        case .idle: hovering ? .solid : .faint
        case .locked: hovering ? .solid : .frosted
        default: .solid
        }
    }

    /// The kind of change, which picks the curve and the time.
    public enum Move: Hashable, Sendable {
        /// Nothing to move.
        case none
        /// From the idle mark (or the lock) to something active: it grows out of the mark.
        case expand
        /// From one active state to another: the same dark capsule changes size.
        case morph
        /// Back to the idle mark: the mirror of `expand`.
        case contract
        /// The pointer over the idle mark or the lock.
        case hover
        /// After a paste, the bright mark dims to idle.
        case settle

        /// Whether one surface to another expands, morphs or contracts.
        public static func between(_ from: Surface, _ to: Surface, sameFace: Bool) -> Move {
            switch (from == .solid, to == .solid) {
            case (false, true): .expand
            case (true, false): .contract
            case (true, true): .morph
            case (false, false): sameFace && from == to ? .none : .morph
            }
        }
    }

    /// A cubic Bézier timing curve, as in CSS `cubic-bezier()`.
    public struct Curve: Hashable, Sendable {
        public let x1, y1, x2, y2: Double

        /// Strong ease-out: starts fast, so the response is seen at once. Entering and leaving.
        public static let easeOut = Curve(x1: 0.23, y1: 1, x2: 0.32, y2: 1)
        /// iOS's drawer curve: a softer ease-out with a long settle. For the capsule changing
        /// shape on screen. Not a strong ease-in-out (0.77, 0, 0.175, 1): its slow start
        /// left the capsule a few frames behind the content it was making room for.
        public static let drawer = Curve(x1: 0.32, y1: 0.72, x2: 0, y2: 1)
        /// CSS `ease`: colour and fill changes.
        public static let ease = Curve(x1: 0.25, y1: 0.1, x2: 0.25, y2: 1)
    }

    /// One animation: a curve and how long it takes, in seconds.
    public struct Timing: Hashable, Sendable {
        public let curve: Curve
        public let duration: Double

        public init(_ curve: Curve, _ duration: Double) {
            self.curve = curve
            self.duration = duration
        }
    }

    /// What one move looks like. `shape` is the capsule's size and fill; `content` is
    /// the new face fading in; `leave` is the old face fading out, always quicker, so
    /// two faces are never both clear at once. With Reduce Motion the size and fill
    /// change at once and only the fade is left (`shape` is nil).
    public struct Motion: Hashable, Sendable {
        public let shape: Timing?
        public let content: Timing
        public let leave: Timing
        /// The new face starts at this scale (never 0) and this blur, in points.
        public let scale: Double
        public let blur: Double

        public static func of(_ move: Move, reduceMotion: Bool) -> Motion {
            typealias D = MotionDuration
            if reduceMotion {
                let fade = Timing(.ease, D.reducedIn)
                return Motion(shape: nil, content: fade, leave: Timing(.ease, D.swap), scale: 1, blur: 0)
            }
            let shape: Timing =
                switch move {
                case .expand: Timing(.easeOut, D.enter)
                case .morph, .none: Timing(.drawer, D.move)
                case .contract: Timing(.easeOut, D.exit)
                case .hover: Timing(.easeOut, D.hover)
                case .settle: Timing(.ease, D.settle)
                }
            return Motion(
                shape: shape, content: Timing(.easeOut, shape.duration), leave: Timing(.easeOut, D.swap),
                scale: 0.96, blur: 3)
        }
    }

    /// How long the bright mark stays after a paste before it dims to idle.
    public static let landedFor: Duration = .milliseconds(450)
}

/// The pill's state as drawn: what it shows, whether the pointer is over it, and
/// whether it's in the moment after a paste. Each change says how to get there.
public struct PillStage: Equatable, Sendable {
    public private(set) var pill = Pill.idle
    public private(set) var hovering = false
    /// Just pasted: the mark shows bright on the dark capsule, until `settle()`.
    public private(set) var landed = false

    public init() {}

    public var face: Pill.Face { pill.face(hovering: hovering) }

    public var playback: Bool { face == .speaking }
    public func showsGlow(solid: Bool) -> Bool { playback && !solid }
    public var showsFinish: Bool { pill == .handsFree && hovering && !startedUnderPointer }
    private var startedUnderPointer = false

    public var surface: Pill.Surface {
        landed && face == .mark ? .solid : pill.surface(hovering: hovering)
    }

    /// Shows a new state. Noninteractive faces lose hover. `landed`:
    /// back to idle because the text was just pasted, so the capsule comes back to the
    /// mark's size but stays dark with the mark bright, until `settle()`.
    public mutating func show(_ next: Pill, landed: Bool = false) -> Pill.Move {
        let before = (face, surface)
        if pill != next { startedUnderPointer = next == .handsFree && hovering }
        pill = next
        self.landed = landed && next == .idle
        if !next.takesHover { hovering = false }
        if self.landed { hovering = false }
        return move(from: before)
    }

    /// Hover reveals a shortcut, a lock explanation or the hands-free finish action.
    public mutating func hover(_ on: Bool) -> Pill.Move {
        let on = on && pill.takesHover
        guard on != hovering else { return .none }
        if !on { startedUnderPointer = false }
        hovering = on
        landed = false
        return .hover
    }

    /// The moment after a paste is over: the mark dims to idle.
    public mutating func settle() -> Pill.Move {
        guard landed else { return .none }
        landed = false
        return .settle
    }

    private func move(from before: (Pill.Face, Pill.Surface)) -> Pill.Move {
        if before == (face, surface) { return pill == .idle ? .none : .morph }
        return .between(before.1, surface, sameFace: before.0 == face)
    }
}

extension Pill {
    /// Track the hint too so a mouse start keeps the bars visible.
    var takesHover: Bool {
        switch self {
        case .idle, .locked, .hint, .handsFree: true
        default: false
        }
    }
}

/// Morse's motion durations in seconds (ADR 0061, reviewed with `review-animations`). The
/// pill, marks and board take their timings from these. Window navigation and anything a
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
