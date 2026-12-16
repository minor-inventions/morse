import AppKit
import MorseContext
import MorseCore
import MorseInsert
import MorseOverlay

extension AppModel {
    /// Draws this answer's marks over the window Morse looked at, while it stays in front,
    /// where it was, and clear of passwords.
    func markStage(for look: ScreenReader.Observation) -> MarkStage? {
        let window = look.window
        guard window.isCurrent else { return nil }
        let stage = MarkStage(
            canvas: overlay, window: look.screen.window,
            windowNow: { ScreenReader.windowFrame(pid: window.pid) },
            allowed: {
                let now = FrontApp.current()
                guard window.isCurrent else { return false }
                return ScreenPrivacy.verdict(
                    front: now, secureInput: SecureInput.isSecret(front: now), passwordField: FocusedField.isPassword())
                    == .look
            })
        scrollWatch.track(stage)
        return stage
    }
}

/// Window geometry alone can't detect a scroll: a scroll or a click anywhere after Morse
/// looked takes this answer's marks away.
@MainActor
final class ScrollWatch {
    private var monitor: Any?
    private weak var target: MarkStage?
    private var scrolled = false

    /// Starts watching, as Morse looks at the window.
    func watch() {
        stop()
        scrolled = false
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown]) { [weak self] _ in
            self?.scrolled = true
            self?.target?.invalidate()
        }
    }

    /// The marks to take away; at once if the user already scrolled or clicked.
    func track(_ stage: MarkStage) {
        target = stage
        if scrolled || monitor == nil { stage.invalidate() }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        target = nil
    }
}
