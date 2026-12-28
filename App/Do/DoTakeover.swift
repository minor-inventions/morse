import AppKit
import MorseDo

/// Local and global monitors share one policy and never swallow the user's events.
@MainActor
final class DoTakeover {
    private let tookOver: @MainActor (DriveGesture) -> Void
    private var monitors: [Any] = []

    init(_ tookOver: @escaping @MainActor (DriveGesture) -> Void) {
        self.tookOver = tookOver
    }

    func watch() {
        guard AppDefaults.launch.acceptsInput else { return }
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged,
            .otherMouseDragged, .keyDown, .scrollWheel,
        ]
        let own: @MainActor (NSEvent) -> Void = { [tookOver] event in
            if let gesture = DriveGesture(
                event.type, tag: event.cgEvent?.getIntegerValueField(.eventSourceUserData),
                keyCode: event.type == .keyDown ? event.keyCode : nil)
            {
                tookOver(gesture)
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mask,
            handler: { event in
                MainActor.assumeIsolated { own(event) }
            })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: { event in
                MainActor.assumeIsolated { own(event) }
                return event
            })
        {
            monitors.append(local)
        }
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
    }
}
