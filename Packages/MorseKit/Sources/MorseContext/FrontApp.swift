import AppKit

/// The app the user is talking to. Read on keypress only.
public struct FrontApp: Sendable, Equatable {
    public let name: String
    public let bundleID: String?
    /// Its process, for finding what's running inside it (Claude Code in a terminal).
    public let pid: Int32?

    public init(name: String, bundleID: String?, pid: Int32? = nil) {
        self.name = name
        self.bundleID = bundleID
        self.pid = pid
    }

    @MainActor
    public static func current() -> FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return FrontApp(
            name: app.localizedName ?? "Unknown app", bundleID: app.bundleIdentifier, pid: app.processIdentifier)
    }
}
