import AppKit
import MorseDo

/// Drive mode shares the pointer and keyboard: the user's own movement, click, scroll or key
/// (not one Morse posted, nor Esc), in any app or in Morse's own windows, stops the task, and
/// the Mac is theirs again.
@MainActor
final class DoTakeover {
    private let session: AgentSession
    private let guide: GuideMarks
    private var monitors: [Any] = []

    init(session: AgentSession, guide: GuideMarks) {
        self.session = session
        self.guide = guide
    }

    func update(_ phase: AgentSession.Phase, drive: Bool) {
        switch phase {
        case .confirming, .failed: guide.end()
        default: break
        }
        if phase.isRunning, drive { watch() } else { stop() }
    }

    private func watch() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged,
            .keyDown, .scrollWheel, .leftMouseUp,
        ]
        let own: @MainActor (NSEvent) -> Void = { [weak self] event in
            guard let self, !self.monitors.isEmpty else { return }
            if let cg = event.cgEvent, cg.getIntegerValueField(.eventSourceUserData) == morseInputTag {
                guard
                    let feedback = DriveFeedback(
                        tag: morseInputTag, source: cg.getIntegerValueField(.eventSourceUnixProcessID), type: cg.type)
                else { return }
                guard self.session.phase.isRunning, !self.session.escapeArmed else { return }
                if case .confirming = self.session.phase { return }
                self.guide.clearMark()
                guard !MacObserver.passwordInFront() else { return self.guide.cursor.clear() }
                self.guide.cursor.show(at: cg.location, dragging: feedback == .drag)
                return
            }
            // Button-up was added for the animation only. Keep the takeover mask unchanged.
            guard event.type != .leftMouseUp, !(event.type == .keyDown && event.keyCode == 53) else { return }
            self.guide.cursor.clear()
            self.session.takeOver()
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

    private func stop() {
        guide.cursor.clear()
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
    }
}
