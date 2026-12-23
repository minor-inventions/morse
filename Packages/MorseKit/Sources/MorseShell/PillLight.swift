import Foundation

/// How much of each thing is going on, 0...1. They cross over as the face changes.
public struct PillMood: Equatable, Sendable {
    /// 0 at rest, 1 while anything shows.
    public var awake: Double
    public var listening = 0.0
    public var working = 0.0
    /// A task ended well: the green check. Pasted text stays white.
    public var finished = 0.0
    public var trouble = 0.0

    public init(_ face: NotchFace) {
        awake = face == .resting ? 0 : 1
        switch face {
        case .listening, .handsFree, .assistant(.listening), .chat(.chat(.listening)): listening = 1
        case .working, .cleaning, .assistant(.working), .assistant(.saying), .chat(.chat(.working)),
            .chat(.assistant(.working)), .chat(.assistant(.saying)):
            working = 1
        case .assistant(.ended(.done, _)), .chat(.assistant(.ended(.done, _))): finished = 1
        case .problem, .chat(.problem), .assistant(.ended(.failed, _)), .chat(.assistant(.ended(.failed, _))):
            trouble = 1
        default: break
        }
    }

    /// It moves for as long as this lasts, and otherwise comes to rest.
    public var busy: Bool { listening + working > 0 }
}

/// What Morse's light, under the notch or around the pill, needs from one frame to the next. Everything that draws it shares one,
/// so it moves together.
@MainActor public final class PillLight {
    /// Seconds a color takes to arrive.
    public nonisolated static let turn = 0.9
    /// The light follows a voice by the phrase. The bars show every syllable.
    private static let breath = 0.22

    /// Seconds it has moved for. It stands still while nothing draws it, and carries on from there.
    public private(set) var time = 0.0
    /// Seconds since what Morse is doing last changed.
    public private(set) var since = 0.0
    /// The voice as the light follows it.
    public private(set) var voice = 0.0
    /// The newest sound, 0...1.
    public var sound = 0.0
    private var near = 0.0, last: Date?
    private var color = (finished: 0.0, trouble: 0.0), colored = 0.0, rested = true

    public init() {}

    /// Something else is going on.
    public func change() { since = 0 }

    /// Moves to this frame. Drawing the same one again changes nothing.
    public func advance(to now: Date) {
        // A pause isn't time passed.
        let gone = min(0.1, max(0, now.timeIntervalSince(last ?? now)))
        last = max(now, last ?? now)
        time += gone
        since += gone
        let step = 1 - exp(-gone / Self.breath)
        near += (min(1, max(0, sound)) - near) * step
        voice += (near - voice) * step
    }

    /// The light's color, eased toward what the mood means. It keeps it while the glass closes, so it never
    /// turns back to white on the way out. `lit`: how much of the light is left.
    public func color(_ mood: PillMood, lit: Double, still: Bool) -> (finished: Double, trouble: Double) {
        let step = still ? 1 : max(0, time - colored) / Self.turn
        colored = time
        if mood.awake == 0 {
            // Cleared in the dark: SwiftUI would fade the old color into the next thing that opens.
            if lit < 0.02 { color = (0, 0) }
            rested = true
        } else {
            if rested { (color, rested) = ((0, 0), false) }
            color.finished = Self.near(color.finished, mood.finished, step)
            color.trouble = Self.near(color.trouble, mood.trouble, step)
        }
        return (Self.soft(color.finished), Self.soft(color.trouble))
    }

    private static func soft(_ value: Double) -> Double { value * value * (3 - 2 * value) }

    private static func near(_ value: Double, _ target: Double, _ step: Double) -> Double {
        value < target ? min(target, value + step) : max(target, value - step)
    }
}
