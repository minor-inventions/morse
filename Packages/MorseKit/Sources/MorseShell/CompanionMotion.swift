import Foundation

/// Only the current stroke's turning point is needed, in points relative to the head.
public struct CompanionMotion: Sendable {
    private var edge: CGFloat?
    private var direction: CGFloat = 0
    private var turns = 0
    private var lastStroke: ContinuousClock.Instant?
    private var windowSample: (CGPoint, ContinuousClock.Instant)?

    public init() {}

    public mutating func stroke(x: CGFloat, y: CGFloat, at now: ContinuousClock.Instant) -> Bool {
        guard abs(x) <= 17, abs(y) <= 12 else {
            lastStroke = nil
            return false
        }
        defer { lastStroke = now }
        guard let lastStroke, now - lastStroke < .milliseconds(500), let edge else {
            self.edge = x
            direction = 0
            turns = 0
            return false
        }

        let delta = x - edge
        if delta * direction > 0 {
            self.edge = x
        } else if abs(delta) >= 7 {
            if direction != 0 { turns += 1 }
            direction = delta.sign == .minus ? -1 : 1
            self.edge = x
        }
        return turns >= 2
    }

    /// Window coordinates point up, eye offsets point down. Ignore jumps between drags.
    public mutating func inertia(origin: CGPoint, at now: ContinuousClock.Instant) -> CGSize {
        defer { windowSample = (origin, now) }
        guard let (previous, time) = windowSample, now - time < .milliseconds(120) else { return .zero }
        let dx = previous.x - origin.x
        let dy = origin.y - previous.y
        let scale = 2.6 / hypot(8, hypot(dx, dy))
        return CGSize(width: dx * scale, height: dy * scale)
    }
}
