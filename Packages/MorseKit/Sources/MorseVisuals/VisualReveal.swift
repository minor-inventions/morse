/// Presentation only. The saved scene and its playback clock stay unchanged.
public enum VisualReveal: Sendable, Equatable {
    case immediate, focus, assembly

    public init(kind: Scene.Kind?, fresh: Bool, reduced: Bool) {
        guard fresh, !reduced else { self = .immediate; return }
        switch kind {
        case .crank, .gears, .assembly: self = .assembly
        default: self = .focus
        }
    }

    public var duration: Double {
        switch self {
        case .immediate: 0
        case .focus: 0.55
        case .assembly: 0.95
        }
    }

    public struct Step: Sendable {
        public let elapsed: Double
        public init(elapsed: Double) { self.elapsed = elapsed }

        /// Hold the pose that normal playback will reach halfway through the ramp.
        /// The ramp meets playback at the same angle and angular velocity.
        public var poseTime: Double {
            let end = VisualReveal.assembly.duration
            guard elapsed < end else { return elapsed }
            let ramp = 0.26
            let t = max(0, elapsed - (end - ramp))
            return end - ramp / 2 + t * t / (2 * ramp)
        }

        public func progress(_ start: Double, _ end: Double) -> Double {
            let t = min(1, max(0, (elapsed - start) / (end - start)))
            return t * t * (3 - 2 * t)
        }

        public func arrival(index: Int, count: Int) -> Double {
            0.52 * Double(index) / Double(max(1, count - 1))
        }
    }
}
