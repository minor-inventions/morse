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

        private func progress(_ start: Double, _ end: Double) -> Double {
            let t = min(1, max(0, (elapsed - start) / (end - start)))
            return t * t * (3 - 2 * t)
        }

        private func arrival(index: Int, count: Int) -> Double {
            0.52 * Double(index) / Double(max(1, count - 1))
        }
    }

    public struct Trace: Sendable {
        public let start, end, opacity: Double
        fileprivate init?(_ progress: Double) {
            guard progress > 0, progress < 1 else { return nil }
            start = max(0, progress - 0.36)
            end = progress
            opacity = min(1, (1 - progress) * 6)
        }
    }

    public struct Part: Sendable {
        public let opacity, offset, caption: Double
        public let trace: Trace?
    }
}

extension VisualReveal.Step {
    public static let complete = Self(elapsed: VisualReveal.assembly.duration)
    public var shaftOpacity: Double { progress(0, 0.18) }
    public var ratioOpacity: Double { progress(0.58, 0.92) }
    public var highlightOpacity: Double { progress(0.76, 0.95) }

    public func assemblyPart(index: Int, count: Int, distanceFromCenter: Double) -> VisualReveal.Part {
        let start = arrival(index: index, count: count)
        let opacity = progress(start, start + 0.32)
        return .init(
            opacity: opacity, offset: distanceFromCenter * 0.12 * (1 - opacity),
            caption: progress(start + 0.21, start + 0.42), trace: .init(progress(start, start + 0.4)))
    }

    public func gear(index: Int, count: Int) -> VisualReveal.Part {
        let start = arrival(index: index, count: count)
        return .init(
            opacity: progress(start, start + 0.31), offset: 0,
            caption: progress(start + 0.21, start + 0.42), trace: .init(progress(start, start + 0.4)))
    }

    /// Indices follow the crank's editable targets, in order from flywheel to cylinder.
    public func crank(_ index: Int) -> VisualReveal.Part {
        let start: Double
        let trace: VisualReveal.Trace?
        switch index {
        case 0: start = 0.44; trace = .init(progress(0.55, 0.95))
        case 1: start = 0.25; trace = .init(progress(0.26, 0.55))
        case 2: start = 0; trace = .init(progress(0, 0.26))
        default: start = 0; trace = nil
        }
        let opacity = progress(start, start + 0.32)
        return .init(
            opacity: opacity, offset: index == 3 ? 20 * (1 - opacity) : 0,
            caption: opacity * progress(start + 0.25, start + 0.51), trace: trace)
    }
}
