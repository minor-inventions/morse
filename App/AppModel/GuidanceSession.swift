import AppKit
import MorseAgent
import MorseContext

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
    private var settling: Task<Void, Never>?

    func stopWatching() {
        watching?.cancel()
        watching = nil
        settling?.cancel()
        settling = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func hide() {
        panel.hide()
        stopWatching()
    }

    /// While the user has explicitly pinned a step, dismiss stale ink on scroll or
    /// click. Only a single armed click inside this window may request a check.
    func watchPointer(clear: @MainActor @escaping () -> Void, check: @MainActor @escaping () -> Void) -> Bool {
        guard monitor == nil, guide?.state == .waiting || guide?.armed == true else { return true }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .scrollWheel]) { [weak self] event in
            guard let self else { return }
            clear()
            guard event.type == .leftMouseUp, self.guide?.armed == true, self.settling == nil,
                let point = event.cgEvent?.location, self.window?.isCurrent == true,
                let pid = self.window?.pid, ScreenReader.windowFrame(pid: pid)?.contains(point) == true
            else { return }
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
