import Foundation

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
