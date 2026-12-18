import AppKit
import MorseDo

/// Drive mode shares the pointer and keyboard: the user's own movement, click, scroll or key
/// (not one Morse posted, nor Esc), in any app or in Morse's own windows, stops the task, and
/// the Mac is theirs again.
@MainActor
final class DoTakeover {
    private let tookOver: @MainActor () -> Void
    private var monitors: [Any] = []

    init(_ tookOver: @escaping @MainActor () -> Void) {
        self.tookOver = tookOver
    }

    func watch() {
        guard AppDefaults.launch.acceptsInput else { return }
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged,
            .keyDown, .scrollWheel,
        ]
        let own: @MainActor (NSEvent) -> Void = { [tookOver] event in
            guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != morseInputTag,
                !(event.type == .keyDown && event.keyCode == 53)
            else { return }
            tookOver()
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
