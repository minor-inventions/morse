import AppKit

/// The app the user is talking to. Read on keypress only.
public struct FrontApp: Sendable, Equatable {
    public let name: String
    public let bundleID: String?

    @MainActor
    public static func current() -> FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return FrontApp(name: app.localizedName ?? "Unknown app", bundleID: app.bundleIdentifier)
    }
}
