import CoreGraphics
import Foundation

/// How to follow the pointer. Near where Morse takes clicks every move is heard, so a press right
/// after crossing an edge reaches the right app. macOS charges more for telling Morse about a move
/// than Morse spends on it, so far away it looks `rate` times a second while the pointer moves.
public struct PointerWatch: Sendable {
    public static let rate = 60.0
    public static let quiet: TimeInterval = 0.5
    /// How far around those areas every move is heard. A pointer has to do 12,000 points a second,
    /// a laptop's screen in an eighth of one, to cross it between two looks, and one that's about to
    /// stop and click is already slowing down.
    public static let band: CGFloat = 200
    /// Moves heard again this far past the band, so a pointer along its edge doesn't flip each time.
    static let slack: CGFloat = 40
    /// Looks go on this long after listening starts: macOS takes a moment to send the first move.
    static let overlap: TimeInterval = 0.1

    public struct Look: Equatable, Sendable {
        public enum Next: Sendable { case look, listen, stop }
        public var moved: Bool
        /// `listen`: hear every move from now on, and keep looking until `stop`.
        public var next = Next.look
    }

    private enum Phase { case hearing, looking, handing(until: TimeInterval) }
    private var phase = Phase.hearing
    private var last: CGPoint?
    private var movedAt: TimeInterval = 0

    public init() {}

    private func isNear(_ point: CGPoint, _ areas: [CGRect]) -> Bool {
        let far = if case .looking = phase { Self.band } else { Self.band + Self.slack }
        return areas.contains { $0.insetBy(dx: -far, dy: -far).contains(point) }
    }

    /// A move was heard. Whether to stop listening and look instead.
    public mutating func heard(_ point: CGPoint, near areas: [CGRect], at time: TimeInterval) -> Bool {
        last = point
        if case .looking = phase { return false }
        guard !isNear(point, areas) else { return false }
        phase = .looking
        movedAt = time
        return true
    }

    public mutating func look(_ point: CGPoint, near areas: [CGRect], at time: TimeInterval) -> Look {
        let moved = point != last
        last = point
        switch phase {
        case .looking:
            if moved { movedAt = time }
            guard isNear(point, areas) || time - movedAt >= Self.quiet else { return Look(moved: moved) }
            phase = .handing(until: time + Self.overlap)
            return Look(moved: moved, next: .listen)
        case .handing(let until) where time < until: return Look(moved: moved)
        case .handing, .hearing:
            phase = .hearing
            return Look(moved: moved, next: .stop)
        }
    }
}
