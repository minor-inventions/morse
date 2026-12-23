import AppKit

/// A System Settings privacy list Morse asks to be in by hand: macOS has no dialog that
/// adds it already switched on.
public enum PrivacyList: String, Sendable, CaseIterable {
    /// Pasting, and hearing a lone modifier key.
    case accessibility = "Accessibility"
    /// Control's pictures and the assistant's.
    case screenRecording = "ScreenCapture"
}

/// Track unanswered requests only for this launch. A negative check can be stale.
/// Opening Settings again must never remove a permission the user just granted.
public struct PrivacyEntry {
    private var pending = Set<PrivacyPage>()

    public init() {}

    public mutating func instructions(for page: PrivacyPage, app: String) -> String {
        let retry = !pending.insert(page).inserted
        return page.line(retry: retry, app: app)
    }

    public mutating func granted(_ page: PrivacyPage) {
        pending.remove(page)
    }

    /// Whether macOS is running this app from a copy in a random folder, as it does with an
    /// app opened from a download without moving it first. Rows added there don't last.
    public static func isTranslocated(_ bundlePath: String) -> Bool {
        bundlePath.contains("/AppTranslocation/")
    }
}

/// Write a file URL directly. A promised app copy can give Settings a temporary
/// drag-cache path instead of the installed bundle. Never offer move or delete.
public enum PrivacyDrag {
    public static var application: NSURL { Bundle.main.bundleURL as NSURL }
    public static var operations: NSDragOperation { [.copy, .generic, .link] }
    public static func accepted(_ result: NSDragOperation) -> Bool {
        !result.intersection(operations).isEmpty
    }
}

/// Window visibility controls the panel. Only the Settings process lifetime
/// controls the watcher, with a short grace period for the initial launch.
public struct PrivacyWatch {
    public enum Action { case show, hide, stop }
    private let launchDeadline: Date
    private var started = false

    public init(now: Date = Date()) {
        launchDeadline = now.addingTimeInterval(10)
    }

    public mutating func update(visible: Bool, running: @autoclosure () -> Bool, now: Date = Date()) -> Action {
        if visible || running() {
            started = true
            return visible ? .show : .hide
        }
        return started || now >= launchDeadline ? .stop : .hide
    }
}
