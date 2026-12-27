import CoreGraphics
import Foundation

/// A coding agent waiting for you, as the idle face shows it (docs/design/pill-motion.md,
/// "Something's waiting"): the orange dot, and one glance at it. Plain values: the app's eyes
/// play the glance, and nothing here keeps time.
extension IdleMorse {
    /// What the glance needs to know of the agents' list (`Waiting` in MorseAgentWaiting).
    public enum Arrival: Equatable, Sendable {
        case done
        case needsYou
    }

    public struct Agents: Equatable, Sendable {
        /// Anything waits: the dot is orange.
        public private(set) var waiting = false
        /// One more each time something arrives while nothing waited: a glance owed. The eyes
        /// play each number once, when they can (awake, at rest, without Reduce Motion), so
        /// anything arriving after it only changes the hover list.
        public private(set) var glance = 0
        /// The owed glance adds the waking pop: something arrived that needs you. A glance
        /// owed during a dictation goes to the newest arrival, so a "needs you" that comes
        /// before the take ends still pops.
        public private(set) var pops = false

        public init() {}

        /// The list changed: whether anything waits now, and what just arrived, if anything.
        /// Returns whether what the face shows changed.
        @discardableResult
        public mutating func update(waiting now: Bool, arrived: Arrival?) -> Bool {
            let before = self
            if !now {
                waiting = false
                pops = false
            } else if let arrived {
                if !waiting {
                    glance += 1
                    pops = arrived == .needsYou
                } else {
                    pops = pops || arrived == .needsYou
                }
                waiting = true
            } else {
                waiting = true
            }
            return before != self
        }

        /// Whether eyes that last played glance `played` play one now.
        public func owesGlance(after played: Int, asleep: Bool, reduceMotion: Bool) -> Bool {
            waiting && glance > played && !asleep && !reduceMotion
        }
    }

    /// The look before a glance owed has played: the eyes where they were.
    public var lookBeforeGlance: Look { look(glancing: false) }

    func look(glancing: Bool) -> Look {
        var look = Look()
        // Also with Reduce Motion, where nothing widens: the lid stays down and still.
        look.late = lateNight ? 1 : 0
        look.waiting = agents.waiting
        if asleep {
            look.closed = !reduceMotion
            look.drop = reduceMotion ? 0 : Tuning.drop
            look.dim = Tuning.dim
        } else if !reduceMotion {
            // The pointer near him wins; once it's gone the eyes go back to the dot.
            look.gaze = attention > 0 || !glancing || !agents.waiting ? gazeTarget : Tuning.Waiting.gaze
            look.widen = attention * Tuning.widen
        }
        return look
    }
}

extension IdleMorse.Tuning {
    /// Something's waiting (Savi's design sheet, 2026-12-26).
    public enum Waiting {
        /// Where the eyes rest while it waits: toward the dot on his left and a little down,
        /// before `Head.fit` keeps them inside the head.
        public static let gaze = CGSize(width: -1.5, height: 0.6)
        /// The glance eases there with this time constant, slower than following the pointer:
        /// one deliberate look, done in about half a second.
        public static let settle = 0.12
        /// A "needs you" glance pops (`pop`, over `popTime`) this long after it starts, as the
        /// eyes arrive.
        public static let popDelay = 0.16
        /// The dot, as a share of the head's height, and its centre's distance left of the
        /// head's, from the sheet's 27 × 16 mark.
        public static let dot: CGFloat = 0.45
        public static let dotOffset: CGFloat = 1.07
        /// The bottom pill's sleeping face has no pointer to follow: its eyes open onto the dot and
        /// a "needs you" pops them this share taller, the notch's waking pop at the pill's size.
        public static let pillPop: CGFloat = 0.2
        /// In the bottom pill's 46 pt capsule the face moves this far right to make room for the dot.
        public static let pillShift: CGFloat = 2.5
        /// The dot turns orange over this long. Reduce Motion: at once.
        public static let fade = 0.2
    }
}
