import AppKit
import MorseControl

/// One pair of observers for the visible session. Never discard or modify
/// a person's incoming event. Stop our own task and let their input through.
@MainActor final class ControlMonitor {
    private var takeover: Any?
    private var activation: NSObjectProtocol?

    func start(_ session: ControlCoordinator) {
        stop()
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        takeover = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak session] event in
            MainActor.assumeIsolated {
                guard let session else { return }
                if let raw = event.cgEvent, MacControlDesktop.issued(raw) || session.desktop.issuedByHelper(raw) {
                    return
                }
                session.close()
            }
        }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak session] _ in
            MainActor.assumeIsolated {
                guard let session, !session.launching, session.desktop.frontmost?.pid != session.frontPID else {
                    return
                }
                session.close()
            }
        }
    }

    func stop() {
        if let takeover { NSEvent.removeMonitor(takeover) }
        takeover = nil
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
    }
}
