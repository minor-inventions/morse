import Foundation

/// Elapsed time controls disclosure only. Never infer renderer progress from a timer.
public enum DrawingHint: Equatable, Sendable {
    case silent, drawing, checking

    public init(elapsed: Duration, checking: Bool) {
        if elapsed < .seconds(8) {
            self = .silent
        } else if elapsed >= .seconds(20) && checking {
            self = .checking
        } else {
            self = .drawing
        }
    }
}
