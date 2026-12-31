import CoreGraphics
import Foundation

/// When to look at the pointer. macOS charges more for telling Morse about each move than Morse
/// spends acting on it, so the first move only starts a look `rate` times a second, and moves are
/// listened for again once the pointer has been still for `quiet`.
public struct PointerWatch: Sendable {
    public static let rate = 60.0
    public static let quiet: TimeInterval = 0.5

    public enum Look: Equatable, Sendable {
        case moved, still
        /// Stop looking and listen for the next move.
        case done
    }

    private var last: CGPoint?
    private var movedAt: TimeInterval = 0

    public init() {}

    public var looking: Bool { last != nil }

    /// A move was heard, with the pointer now at `point`.
    public mutating func start(_ point: CGPoint, at time: TimeInterval) {
        (last, movedAt) = (point, time)
    }

    public mutating func look(_ point: CGPoint, at time: TimeInterval) -> Look {
        guard point == last else {
            start(point, at: time)
            return .moved
        }
        guard time - movedAt >= Self.quiet else { return .still }
        last = nil
        return .done
    }
}
