import CoreGraphics

/// The system calls `DriveInput` makes a key with and posts every event with. A test stands in
/// for macOS, so it never posts real input.
struct DriveCalls: Sendable {
    static var source: CGEventSource? { CGEventSource(stateID: .hidSystemState) }

    /// Nil when macOS refuses to make the event.
    var key: @Sendable (CGKeyCode, _ down: Bool) -> CGEvent? = {
        CGEvent(keyboardEventSource: source, virtualKey: $0, keyDown: $1)
    }
    /// To the process given, otherwise through the system.
    var post: @Sendable (CGEvent, Int32?) -> Void = { event, pid in
        if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
    }
}
