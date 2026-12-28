import CoreGraphics

/// The system calls `DriveInput` makes and posts every event with, and its pauses in between. A
/// test stands in for macOS, so it never posts real input.
struct DriveCalls: Sendable {
    static var source: CGEventSource? { CGEventSource(stateID: .hidSystemState) }

    /// Nil when macOS refuses to make the event, as for the mouse and the wheel.
    var key: @Sendable (CGKeyCode, _ down: Bool) -> CGEvent? = {
        CGEvent(keyboardEventSource: source, virtualKey: $0, keyDown: $1)
    }
    var mouse: @Sendable (CGEventType, CGPoint, CGMouseButton) -> CGEvent? = {
        CGEvent(mouseEventSource: source, mouseType: $0, mouseCursorPosition: $1, mouseButton: $2)
    }
    /// Lines, positive up and left. Its place is where the pointer is when it's made.
    var scroll: @Sendable (_ up: Int32, _ left: Int32) -> CGEvent? = {
        CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2, wheel1: $0, wheel2: $1, wheel3: 0)
    }
    /// The modifiers held now, bit for bit as an event made now gets them.
    var flags: @Sendable () -> CGEventFlags = { CGEventSource.flagsState(.hidSystemState) }
    var topmost: @Sendable (CGPoint) -> CuaWindowRef? = { MacWindows().topmost(at: $0) }
    var cursor: (@Sendable () -> CGPoint?)?
    /// A stop cuts it short.
    var pause: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    /// To the process given, otherwise through the system.
    var post: @Sendable (CGEvent, Int32?) -> Void = { event, pid in
        if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
    }
}
