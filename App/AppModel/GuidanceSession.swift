import AppKit
import MorseAgent
import MorseContext
import MorseOverlay

/// All state for one visible guide. No window contents, pointer trail or click
/// locations survive a check. The AX handle distinguishes two windows of one app.
@MainActor
final class GuidanceSession {
    let panel = GuidancePanel()
    var guide: Walkthrough?
    var pinned = false
    var window: ScreenReader.Window?
    var frame: CGRect?
    var evidence: Walkthrough.Evidence?
    var revision = 0
    var brief: String?
    var notice: String?
    var watching: Task<Void, Never>?
    private var monitor: Any?
    private var scrollMonitor: Any?
    private weak var target: MarkStage?
    private var scrolled = false
    private var settling: Task<Void, Never>?
    private var pressedInside = false

    func stopWatching() {
        watching?.cancel()
        watching = nil
        stopPointer()
    }

    func stopPointer() {
        settling?.cancel()
        settling = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pressedInside = false
    }

    func hide() {
        panel.hide()
        stopWatching()
        stopScrolling()
    }

    func stopScrolling() {
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        target = nil
    }

    /// Window geometry alone can't detect a scroll, even in an ordinary Ask.
    func watchScroll() {
        stopScrolling()
        scrolled = false
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown]) { [weak self] _ in
            self?.scrolled = true
            self?.target?.invalidate()
        }
    }

    func track(_ stage: MarkStage) {
        target = stage
        if scrolled || scrollMonitor == nil { stage.invalidate() }
    }

    /// Only a single armed click inside this window may request a check.
    func watchPointer(check: @MainActor @escaping () -> Void) -> Bool {
        guard monitor == nil, guide?.armed == true else { return true }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .scrollWheel]) {
            [weak self] event in
            guard let self else { return }
            let beganHere = self.pressedInside
            self.pressedInside = false
            guard event.type != .scrollWheel, self.guide?.armed == true, self.settling == nil,
                let point = event.cgEvent?.location, self.window?.owns(point) == true
            else { return }
            if event.type == .leftMouseDown { return self.pressedInside = true }
            guard beganHere else { return }
            self.settling = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, let self, self.guide?.armed == true else { return }
                self.settling = nil
                check()
            }
        }
        return monitor != nil
    }
}
