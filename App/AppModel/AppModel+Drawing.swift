import AppKit
import MorseContext
import MorseCore
import MorseInsert
import MorseOverlay

extension AppModel {
    /// Draws this answer's marks over the window Morse looked at, while it stays in front,
    /// where it was, and clear of passwords. `watch` is the scroll watch started with the look.
    func markStage(for look: ScreenReader.Observation, watch: ScrollWatch.Token?) -> MarkStage? {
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
        scrollWatch.track(stage, for: watch)
        return stage
    }
}

/// Window geometry alone can't detect a scroll: a scroll or a click anywhere after Morse
/// looked takes this answer's marks away. One watch at a time, from the look until the
/// answer's marks can no longer show; each has a token, so ending an old one can't end a
/// newer question's.
@MainActor
final class ScrollWatch {
    struct Token: Equatable {
        fileprivate let id: Int
    }

    private var monitor: Any?
    private weak var target: MarkStage?
    private var scrolled = false
    private var current: Token?
    private var count = 0

    /// Starts watching, as Morse looks at the window. Any earlier watch ends.
    func watch() -> Token {
        stop(current)
        count += 1
        let token = Token(id: count)
        current = token
        scrolled = false
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown]) { [weak self] _ in
            self?.scrolled = true
            self?.target?.invalidate()
        }
        return token
    }

    /// The marks to take away; at once if the user already scrolled or clicked, or the
    /// watch is over. The watch ends when the marks can no longer show.
    func track(_ stage: MarkStage, for token: Token?) {
        stage.onDone = { [weak self] in self?.stop(token) }
        guard let token, token == current, monitor != nil, !scrolled else { return stage.invalidate() }
        target = stage
    }

    /// Ends `token`'s watch; a newer one is left alone.
    func stop(_ token: Token?) {
        guard let token, token == current else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        target = nil
        current = nil
    }
}
