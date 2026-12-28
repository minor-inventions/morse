import AppKit

/// Escape has its own stop shortcut. Only Morse's tagged events are trusted.
public enum DriveGesture: Sendable {
    case movement, takeover

    public init?(_ type: NSEvent.EventType, tag: Int64?, keyCode: UInt16? = nil) {
        guard tag != morseInputTag else { return nil }
        switch type {
        case .mouseMoved: self = .movement
        case .keyDown where keyCode == 53: return nil
        case .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel, .keyDown:
            self = .takeover
        default: return nil
        }
    }
}
