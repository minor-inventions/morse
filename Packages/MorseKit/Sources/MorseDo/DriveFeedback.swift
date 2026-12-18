import CoreGraphics
import Foundation

/// Only pointer feedback for Drive events posted by this copy of Morse.
/// The tag alone is shared by the release, development and CLI builds.
public enum DriveFeedback: Equatable, Sendable {
    case tap, drag

    public init?(tag: Int64, source: Int64, type: CGEventType) {
        guard tag == morseInputTag, source == Int64(getpid()) else { return nil }
        switch type {
        case .leftMouseDragged: self = .drag
        case .leftMouseUp: self = .tap
        default: return nil
        }
    }
}
