import CoreGraphics
import Foundation

/// Morse at rest in the notch (docs/design/pill-motion.md, "In the notch"). It reacts to
/// three things only: where the pointer is, how long since any input, and whether the screen is
/// locked. Never to what's on screen, what's typed, the clipboard or sound. Plain values here;
/// the app draws them, and nothing moves while the pointer is far away and Morse is awake.
public struct IdleMorse: Equatable, Sendable {
    /// Savi's tuning from the playground (2026-12-26), in points as drawn.
    public enum Tuning {
        /// The pointer counts within this distance of the head, in screen points.
        public static let notice: CGFloat = 320
        /// How far the eyes move toward the pointer at most.
        public static let reach: CGFloat = 1.5
        /// The eyes settle on a new target with this time constant, in seconds.
        public static let settle = 0.070
        /// How much taller the eyes get with the pointer on the head (80 % of 1.2 pt).
        public static let widen: CGFloat = 0.8 * 1.2
        /// One blink about this often while the pointer is near, ×0.6 to ×1.4.
        public static let blinkEvery = 5.0
        /// The first blink after the pointer arrives, in seconds.
        public static let firstBlink = 0.9...2.1
        /// A blink: down to this much of the eye's height and back.
        public static let blinkDepth: CGFloat = 0.15
        public static let blinkTime = 0.150
        /// No input for this long and Morse falls asleep. The playground used 10 s to try it;
        /// at that, Morse would be asleep and popping awake all the time while people read.
        public static let sleepAfter: TimeInterval = 180
        /// Falling asleep closes the eyes over this long; waking opens them over `opening`.
        public static let closing = 1.2
        public static let opening = 0.18
        /// Waking pops the eyes this much taller, on a sine over `popTime`.
        public static let pop: CGFloat = 0.75
        public static let popTime = 0.26
        /// Asleep, the head sits this much lower and dims by `dim`.
        public static let drop: CGFloat = 0.6
        public static let dim = 0.2
        /// While asleep, how often to look whether there was input since.
        public static let wakeCheck: TimeInterval = 0.25

        /// In the `LateHours` (Savi's pick, 2026-12-26): a lid over each eye, a little slower.
        public enum Late {
            /// A flat upper lid covers this share of each open eye from the top; the eye keeps its
            /// width and its round bottom.
            public static let lid: CGFloat = 0.4
            /// With the pointer on him (widened all the way), this share of the lid lifts: he perks up.
            public static let perk: CGFloat = 0.5
            /// The eyes settle this much slower, and blink this much less often.
            public static let settle = 1.4
            public static let blinkEvery = 1.3
            /// The lid comes down or lifts over this long when the hour passes.
            public static let easing = 1.2
        }
    }

    /// How much of each open eye the lid covers from the top, 0...1: `Tuning.Late.lid` once `late`
    /// is 1, lifting by `Tuning.Late.perk` as the eyes widen toward the pointer.
    public static func lid(late: CGFloat, widen: CGFloat) -> CGFloat {
        let attention = min(1, max(0, widen / Tuning.widen))
        return Tuning.Late.lid * min(1, max(0, late)) * (1 - Tuning.Late.perk * attention)
    }

    /// The pointer's pull: 1 on the head, 0 at `notice` points and beyond.
    public static func attention(distance: CGFloat) -> CGFloat {
        min(1, max(0, 1 - distance / Tuning.notice))
    }

    /// Where the eyes look for a pointer at `pointer`, from a head at `head`, both in screen
    /// points with y up. The answer is an offset in points with y down, as views draw it.
    public static func gaze(from head: CGPoint, to pointer: CGPoint) -> CGSize {
        let dx = pointer.x - head.x, dy = pointer.y - head.y
        let distance = hypot(dx, dy)
        let pull = attention(distance: distance)
        guard pull > 0, distance > 0.01 else { return .zero }
        let eased = 1 - pow(1 - pull, 3)
        let reach = Tuning.reach * (0.55 + 0.45 * eased)
        return CGSize(width: dx / distance * reach, height: -dy / distance * reach * 0.6)
    }

    /// With Reduce Motion the eyes stay centred, there's no blink or widening, and sleep is
    /// only the fade.
    public var reduceMotion = false
    /// No input for this long and Morse falls asleep.
    public var sleepAfter = Tuning.sleepAfter
    /// How strongly the pointer pulls, 0...1. Nothing to draw while it's 0 and Morse is awake.
    public private(set) var attention: CGFloat = 0
    /// Where the eyes are headed, in points with y down, before `Head.fit`.
    public private(set) var gazeTarget = CGSize.zero
    public private(set) var asleep = false
    public private(set) var locked = false
    /// In the `LateHours`: a lid over each eye, slower eyes and fewer blinks. Asleep still wins.
    public var lateNight = false
    /// Coding agents waiting for you: the orange dot, and the glance owed (`IdleMorse+Waiting`).
    public var agents = Agents()
    /// When Morse fell asleep, on the caller's clock.
    private var sleptAt: TimeInterval = 0

    public init(reduceMotion: Bool = false) {
        self.reduceMotion = reduceMotion
    }

    /// The panel edits a copy to avoid notifying the eyes on unchanged input. A change
    /// to the screen lock matters even when the drawing stays the same.
    public func updating(_ change: (inout Self) -> Void) -> Self? {
        var next = self
        change(&next)
        return next == self ? nil : next
    }

    /// The pointer moved to `pointer` (or left the screen Morse is on: nil). A move is input,
    /// so it wakes Morse unless the screen is locked. Returns whether anything to draw changed.
    @discardableResult
    public mutating func look(at pointer: CGPoint?, head: CGPoint) -> Bool {
        let before = self
        if asleep && !locked { asleep = false }
        if let pointer, !asleep {
            attention = Self.attention(distance: hypot(pointer.x - head.x, pointer.y - head.y))
            gazeTarget = Self.gaze(from: head, to: pointer)
        } else {
            attention = 0
            gazeTarget = .zero
        }
        return before.look != look
    }

    /// The pointer is away from Morse's screen, or Morse isn't at rest: eyes centred.
    @discardableResult
    public mutating func lookAway() -> Bool {
        let before = look
        attention = 0
        gazeTarget = .zero
        return before != look
    }

    /// Checks how long since any input (`idle`, in seconds) at `now` on a steady clock.
    /// Falls asleep after `sleepAfter`, and wakes when there was input since falling asleep
    /// and the screen is unlocked. Returns whether Morse fell asleep or woke.
    @discardableResult
    public mutating func check(idleFor idle: TimeInterval, at now: TimeInterval) -> Bool {
        if asleep {
            guard !locked, idle < now - sleptAt else { return false }
            asleep = false
            return true
        }
        guard idle >= sleepAfter else { return false }
        sleep(at: now)
        return true
    }

    /// The screen locked or unlocked. Locking puts Morse to sleep; unlocking leaves it asleep
    /// until the next input. Returns whether Morse fell asleep.
    @discardableResult
    public mutating func lock(_ on: Bool, at now: TimeInterval) -> Bool {
        locked = on
        guard on, !asleep else { return false }
        sleep(at: now)
        return true
    }

    /// Something other than input woke Morse: the key was pressed, or a take started.
    @discardableResult
    public mutating func wake() -> Bool {
        guard asleep else { return false }
        asleep = false
        locked = false
        return true
    }

    private mutating func sleep(at now: TimeInterval) {
        asleep = true
        sleptAt = now
        attention = 0
        gazeTarget = .zero
    }

    /// How long until the next `check` could change anything: the rest of the idle time while
    /// awake, a quick look while asleep.
    public func nextCheck(idleFor idle: TimeInterval) -> TimeInterval {
        asleep ? Tuning.wakeCheck : max(Tuning.wakeCheck, sleepAfter - idle)
    }

    /// Whether Morse blinks: only while the pointer is near and Morse is awake.
    public var blinks: Bool { attention > 0.05 && !asleep && !reduceMotion }

    /// The wait before a blink; `random` is 0...1. The first comes soon after the pointer arrives;
    /// late at night the ones after it come `Tuning.Late.blinkEvery` times less often.
    public static func blinkDelay(first: Bool, random: Double, lateNight: Bool = false) -> TimeInterval {
        let random = min(1, max(0, random))
        if first {
            let range = Tuning.firstBlink
            return range.lowerBound + (range.upperBound - range.lowerBound) * random
        }
        return Tuning.blinkEvery * (lateNight ? Tuning.Late.blinkEvery : 1) * (0.6 + 0.8 * random)
    }

    /// The eyes' settle time constant, in seconds: a little slower late at night.
    public static func settle(lateNight: Bool) -> TimeInterval {
        Tuning.settle * (lateNight ? Tuning.Late.settle : 1)
    }

    /// What to draw, all in points as drawn, y down.
    public struct Look: Equatable, Sendable {
        /// Where the eyes look, before `Head.fit`.
        public var gaze = CGSize.zero
        /// How much taller the eyes are than at rest.
        public var widen: CGFloat = 0
        /// The eyes are closed lines.
        public var closed = false
        /// How far the head sits lower.
        public var drop: CGFloat = 0
        /// How much fainter the whole face is.
        public var dim = 0.0
        /// 1 in the `LateHours`, else 0: how far the lid is down.
        public var late: CGFloat = 0
        /// A coding agent waits: the dot is orange, and once the glance has played the eyes rest on it.
        public var waiting = false

        /// How much of each open eye the lid covers: `IdleMorse.lid`.
        public var lid: CGFloat { IdleMorse.lid(late: late, widen: widen) }

        public init() {}
    }

    /// What to draw now. While an agent waits and the pointer is away, the eyes look at the dot.
    public var look: Look { look(glancing: true) }

    /// The eyes' height at `t` seconds into a blink, as a share of their open height.
    public static func blink(at t: TimeInterval) -> CGFloat {
        let progress = t / Tuning.blinkTime
        guard progress > 0, progress < 1 else { return 1 }
        return 1 - (1 - Tuning.blinkDepth) * sin(.pi * progress)
    }

    /// The extra height of the waking pop at `t` seconds after waking.
    public static func pop(at t: TimeInterval) -> CGFloat {
        let progress = t / Tuning.popTime
        guard progress > 0, progress < 1 else { return 0 }
        return Tuning.pop * sin(.pi * progress)
    }

    /// SwiftUI's `easeInOut` (a cubic Bézier through 0.42, 0 and 0.58, 1) at `t`, 0...1: the
    /// eyes close and open on the same curve as the head sinks and rises.
    public static func easeInOut(_ t: Double) -> Double {
        guard t > 0, t < 1 else { return min(1, max(0, t)) }
        func bezier(_ s: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s
        }
        var low = 0.0, high = 1.0
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if bezier(middle, 0.42, 0.58) < t { low = middle } else { high = middle }
        }
        return bezier((low + high) / 2, 0, 1)
    }

    /// The two eyes as the app's layers draw them this frame. The app eases `gaze` and `widen`
    /// toward where `look` says, and runs the blink, the pop and the closing on the side.
    public struct Eyes: Equatable, Sendable {
        /// Where the eyes look, already kept inside the head, in points with y down.
        public var gaze = CGSize.zero
        /// How much taller than at rest, in points.
        public var widen: CGFloat = 0
        /// The share of the eyes' height a blink leaves open.
        public var blink: CGFloat = 1
        /// The waking pop's extra height, in points.
        public var pop: CGFloat = 0
        /// 0 open, 1 closed to sleeping lines, already eased.
        public var shut: CGFloat = 0
        /// How far the lid is down, as `Look.late`, eased on the side as the hour passes.
        public var late: CGFloat = 0

        /// How much of each open eye the lid covers, lifting as the eyes widen: `IdleMorse.lid`.
        public var lid: CGFloat { IdleMorse.lid(late: late, widen: widen) }

        public init() {}

        /// Where the eyes are headed for `look`, with a head drawn as `head`.
        public init(_ look: Look, in head: Head) {
            gaze = head.fit(look.gaze)
            widen = look.widen
            shut = look.closed ? 1 : 0
            late = look.late
        }

        /// Closer than this, in points, and the eyes are where they're headed.
        public static let still: CGFloat = 0.05

        /// Whether `gaze` and `widen` are within `still` of `other`'s.
        public func near(_ other: Eyes) -> Bool {
            abs(gaze.width - other.gaze.width) < Self.still && abs(gaze.height - other.gaze.height) < Self.still
                && abs(widen - other.widen) < Self.still
        }

        /// `elapsed` seconds of easing `gaze` and `widen` toward `target`'s, with the `settle`
        /// time constant. Lands on them once `near`. Returns whether they still move.
        public mutating func settle(
            toward target: Eyes, over elapsed: TimeInterval, constant: TimeInterval = Tuning.settle
        ) -> Bool {
            let pull = CGFloat(1 - exp(-max(0, elapsed) / constant))
            gaze.width += (target.gaze.width - gaze.width) * pull
            gaze.height += (target.gaze.height - gaze.height) * pull
            widen += (target.widen - widen) * pull
            guard near(target) else { return true }
            (gaze, widen) = (target.gaze, target.widen)
            return false
        }
    }
}

extension PillHousing {
    /// The centre of Morse's head at rest, in screen points with y up: beside the camera, or
    /// floating below the menu bar.
    public var idleHead: CGPoint {
        floats
            ? CGPoint(x: rect.midX, y: rect.minY - Self.floatGap - 8) : CGPoint(x: rect.maxX + 24, y: rect.midY - 1)
    }
}
