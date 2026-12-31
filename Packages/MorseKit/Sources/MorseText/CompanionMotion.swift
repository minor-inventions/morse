import MorseTextCore

/// One sidebar's current pointer stroke and window movement.
public struct CompanionMotion: Sendable {
    public struct Offset: Equatable, Sendable {
        public static let zero = Offset(width: 0, height: 0)
        public let width: Double
        public let height: Double
    }

    public struct Pose: Equatable, Sendable {
        public let offset: Offset
        public let openness: Double
        public let lean: Double
        public let scratched: Bool
    }

    private var state = [Double](repeating: 0, count: 16)
    private var start: ContinuousClock.Instant?

    public init() {}

    public mutating func follow(x: Double, y: Double, at now: ContinuousClock.Instant) -> Pose {
        let elapsed = milliseconds(at: now)
        let result = morse_text_companion(0, x, y, elapsed, &state, state.count)
        return Pose(
            offset: Offset(width: state[0], height: state[1]),
            openness: state[2], lean: state[3], scratched: result == 2)
    }

    public mutating func inertia(x: Double, y: Double, at now: ContinuousClock.Instant) -> Offset {
        let elapsed = milliseconds(at: now)
        guard morse_text_companion(1, x, y, elapsed, &state, state.count) == 1 else { return .zero }
        return Offset(width: state[4], height: state[5])
    }

    private mutating func milliseconds(at now: ContinuousClock.Instant) -> UInt64 {
        guard let start else {
            self.start = now
            return 0
        }
        let elapsed = (now - start).components
        return UInt64(clamping: elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
    }
}
