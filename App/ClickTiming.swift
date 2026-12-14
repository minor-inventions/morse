import AppKit
import MorseCore

/// How long a click in the main window takes to draw: from the mouse event (or the
/// selection change, without one) to the run loop going idle after it, when the new page
/// or row has been laid out and handed to the window server. One log line per click, no
/// content: read it with `just logs` (category "window").
@MainActor
enum ClickTiming {
    private static let log = Log.make("window")
    private static var pending: (what: String, start: TimeInterval)?

    /// `what` names the page or the kind of row, never its text.
    static func start(_ what: String) {
        let first = pending == nil
        let now = ProcessInfo.processInfo.systemUptime
        // Event timestamps share the uptime clock. A stale one means no click started this.
        let event = NSApp.currentEvent?.timestamp ?? 0
        pending = (what, now - event < 1 ? event : now)
        guard first else { return }
        // Ordered after Core Animation's commit, so the frame is already on its way.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) {
            _, _ in
            MainActor.assumeIsolated {
                guard let (what, start) = pending else { return }
                pending = nil
                let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
                log.info("\(what, privacy: .public) drawn in \(ms, format: .fixed(precision: 1), privacy: .public) ms")
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
