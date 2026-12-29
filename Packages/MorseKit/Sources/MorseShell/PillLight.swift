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
        case .meeting(let meet):
            // Small, it may be there for hours: no light.
            guard meet.opened else {
                awake = 0
                break
            }
            switch meet.state {
            case .starting, .writing: working = 1
            case .ready: finished = 1
            case .failed: trouble = 1
            case .offer, .recording: break
            }
        case .assistant(.ended(.done, _)), .chat(.assistant(.ended(.done, _))): finished = 1
        case .problem, .chat(.problem), .assistant(.ended(.failed, _)), .chat(.assistant(.ended(.failed, _))):
            trouble = 1
        default: break
        }
    }

    /// It moves for as long as this lasts, and otherwise comes to rest.
    public var busy: Bool { listening + working > 0 }
}

/// What Morse's light, under the notch or around the pill, needs from one moment to the next. Everything that draws it
/// shares one, so it moves together. It holds no clock: the light changes only when a voice or what Morse is doing does.
@MainActor public final class PillLight {
    /// The light follows a voice by the phrase. The bars show every syllable.
    private static let breath = 0.22
    /// How often to listen again while the light is still catching up with a voice: as often as the microphone's
    /// levels arrive.
    public nonisolated static let sample = 0.05

    /// The voice as the light follows it.
    public private(set) var voice = 0.0
    private var near = 0.0, last: Date?
    private var held = (finished: 0.0, trouble: 0.0), resting = true

    public init() {}

    /// Hears the newest sound, 0...1, at `now`, and returns the voice as the light follows it, in steps of 1/200 so it
    /// comes to rest once it has caught up. A pause isn't time passed.
    @discardableResult public func hear(_ sound: Double, at now: Date) -> Double {
        let gone = min(0.1, max(0, now.timeIntervalSince(last ?? now)))
        last = max(now, last ?? now)
        let step = 1 - exp(-gone / Self.breath)
        near += (min(1, max(0, sound)) - near) * step
        voice += (near - voice) * step
        return (voice * 200).rounded() / 200
    }

    /// The light's color for a mood. It keeps the last one while the glass closes, so it never turns back to white
    /// on the way out. `fresh`: the glass is opening from rest, so the color is there at once instead of crossing
    /// over from the last one.
    public func tone(_ mood: PillMood) -> (finished: Double, trouble: Double, fresh: Bool) {
        guard mood.awake > 0 else {
            resting = true
            return (held.finished, held.trouble, false)
        }
        let fresh = resting
        resting = false
        held = (mood.finished, mood.trouble)
        return (held.finished, held.trouble, fresh)
    }
}
