import AppKit
import CoreGraphics

/// A window on screen as macOS's window list gives it, without Accessibility or Screen
/// Recording: who owns it, where it is (top-left origin) and its layer.
public struct OnScreenWindow: Equatable, Sendable {
    public var owner: String
    public var bounds: CGRect
    public var layer: Int
    /// The window server's number for it, to order another window just above it.
    public var number: Int

    public init(owner: String, bounds: CGRect, layer: Int, number: Int = 0) {
        self.owner = owner
        self.bounds = bounds
        self.layer = layer
        self.number = number
    }
}

/// System Settings' window, for the panel Morse docks beside it while a permission is asked.
public enum SettingsWindow {
    public static let bundleID = "com.apple.systempreferences"
    /// Space between the panel and the window, and the screen's edge.
    public static let gap: CGFloat = 8
    /// Where the list sits in the window, from its edges, measured on macOS 26: the sidebar
    /// takes the left, the list the rest but for a margin on the right.
    public static let sidebar: CGFloat = 231
    public static let rightMargin: CGFloat = 18

    /// The list's column: the window less the sidebar.
    public static func listColumn(of settings: CGRect) -> CGRect {
        CGRect(
            x: settings.minX + sidebar, y: settings.minY,
            width: max(settings.width - sidebar - rightMargin, 0), height: settings.height)
    }

    /// Its main window: the largest ordinary one it has on screen.
    public static func find(in windows: [OnScreenWindow]) -> OnScreenWindow? {
        windows
            .filter { $0.owner == bundleID && $0.layer == 0 && $0.bounds.width >= 200 && $0.bounds.height >= 200 }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    /// The window list counts down from the main screen's top; AppKit up from its bottom.
    public static func appKit(_ bounds: CGRect, mainScreenHeight: CGFloat) -> CGRect {
        CGRect(x: bounds.minX, y: mainScreenHeight - bounds.maxY, width: bounds.width, height: bounds.height)
    }

    /// Where the panel goes: under the window, centred on the list's column, so the row to
    /// drag sits just below the list it goes into. With no room below, inside the window's
    /// bottom, under the list. Always on `screen` (its visible frame), in AppKit points.
    public static func helperFrame(panel: CGSize, beside settings: CGRect, screen: CGRect) -> CGRect {
        let column = listColumn(of: settings)
        let below = settings.minY - gap - panel.height
        let y = below >= screen.minY + gap ? below : settings.minY + gap * 2
        let x = column.midX - panel.width / 2
        return CGRect(
            x: min(max(x, screen.minX + gap), screen.maxX - gap - panel.width),
            y: min(max(y, screen.minY + gap), screen.maxY - gap - panel.height),
            width: panel.width, height: panel.height)
    }

    /// System Settings' window now, from the window list, with its bounds in AppKit points;
    /// nil when it has none on screen. Needs no permission: only owners, bounds and numbers
    /// are read, never titles.
    @MainActor
    public static func current() -> OnScreenWindow? {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]],
            let mainHeight = NSScreen.screens.first?.frame.height
        else { return nil }
        let settingsPIDs = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier))
        guard !settingsPIDs.isEmpty else { return nil }
        let windows = list.compactMap { info -> OnScreenWindow? in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, settingsPIDs.contains(pid),
                let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return OnScreenWindow(
                owner: bundleID, bounds: rect, layer: info[kCGWindowLayer as String] as? Int ?? 0,
                number: info[kCGWindowNumber as String] as? Int ?? 0)
        }
        guard var window = find(in: windows) else { return nil }
        window.bounds = appKit(window.bounds, mainScreenHeight: mainHeight)
        return window
    }
}
