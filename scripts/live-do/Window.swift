// The browser window a suite works in: a new one, raised before each request and closed at the
// end, so the pages its runs open never pile up in the user's own windows. Through
// Accessibility, which live-do needs anyway, so no new permission is asked for.
import AppKit

/// The suite's window, closed by `finish()`.
nonisolated(unsafe) var browserWindow: BrowserWindow?

struct BrowserWindow {
    let pid: pid_t
    let window: AXUIElement

    /// Browsers that take `--new-window`: Chrome and other Chromium browsers.
    static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "com.brave.Browser", "com.microsoft.edgemac",
    ]

    /// A new window of the default browser, or nil when that isn't a Chromium browser or no new
    /// window showed up within 10 s.
    static func open() -> BrowserWindow? {
        guard let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!),
            let id = Bundle(url: browser)?.bundleIdentifier, chromium.contains(id)
        else { return nil }
        let before = NSRunningApplication.runningApplications(withBundleIdentifier: id).first
            .map { windows(of: $0.processIdentifier) } ?? []
        shell("/usr/bin/open", ["-na", browser.path, "--args", "--new-window", "about:blank"])
        for _ in 0..<20 {
            sleep(ms: 500)
            guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier
            else { continue }
            if let new = windows(of: pid).first(where: { window in !before.contains { CFEqual($0, window) } }) {
                return BrowserWindow(pid: pid, window: new)
            }
        }
        return nil
    }

    /// In front, so what a request opens lands here.
    func raise() {
        NSRunningApplication(processIdentifier: pid)?.activate()
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        sleep(ms: 300)
    }

    /// Closes the window with its close button, and every tab in it.
    func close() {
        var button: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button) == .success,
            let button
        else { return }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }

    private static func windows(of pid: pid_t) -> [AXUIElement] {
        var list: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &list)
            == .success
        else { return [] }
        return list as? [AXUIElement] ?? []
    }
}
