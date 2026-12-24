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

    /// A new window of the default browser, or nil when that isn't a Chromium browser or no
    /// window showed up within 10 s. It opens on a page of live-do's own with a title no other
    /// window has, and only a window showing that title is taken: never a window Chrome
    /// restored, or one of the user's.
    static func open() -> BrowserWindow? {
        guard let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!),
            let id = Bundle(url: browser)?.bundleIdentifier, chromium.contains(id)
        else { return nil }
        let marker = "Morse suite window \(UUID().uuidString)"
        let page = folder.appendingPathComponent("window.html")
        guard (try? Data("<title>\(marker)</title>".utf8).write(to: page)) != nil else { return nil }
        shell("/usr/bin/open", ["-na", browser.path, "--args", "--new-window", page.absoluteString])
        for _ in 0..<20 {
            sleep(ms: 500)
            guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier
            else { continue }
            if let mine = windows(of: pid).first(where: { title(of: $0)?.contains(marker) == true }) {
                return BrowserWindow(pid: pid, window: mine)
            }
        }
        return nil
    }

    /// The browser windows open besides the suite's own. A request that goes wrong can close or change
    /// what's in them, and Morse sends its planner a picture of the screen: the suite never runs over any.
    static func others(than mine: BrowserWindow? = nil) -> Int {
        guard let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!),
            let id = Bundle(url: browser)?.bundleIdentifier
        else { return 0 }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .flatMap { windows(of: $0.processIdentifier) }
            .filter { window in mine.map { !CFEqual(window, $0.window) } ?? true }.count
    }

    /// Whether no window is open, waiting for one that is still closing.
    static func gone(within seconds: Int) -> Bool {
        for _ in 0..<seconds * 4 where others() > 0 { sleep(ms: 250) }
        return others() == 0
    }

    /// False once it has been closed.
    var isOpen: Bool { Self.windows(of: pid).contains { CFEqual($0, window) } }

    /// In front, so what a request opens lands here.
    func raise() {
        NSRunningApplication(processIdentifier: pid)?.activate()
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        sleep(ms: 300)
    }

    /// How many tabs it holds, as Chrome lists them to Accessibility.
    func tabs() -> Int {
        func count(_ element: AXUIElement, _ depth: Int) -> Int {
            var subrole: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
            if subrole as? String == "AXTabButton" { return 1 }
            var children: CFTypeRef?
            guard depth < 12,
                AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success
            else { return 0 }
            return (children as? [AXUIElement] ?? []).reduce(0) { $0 + count($1, depth + 1) }
        }
        return count(window, 0)
    }

    /// Closes another app's window by its title: one the suite opened.
    static func close(in pid: pid_t, titled wanted: String) {
        guard let found = windows(of: pid).first(where: { title(of: $0) == wanted }) else { return }
        BrowserWindow(pid: pid, window: found).close()
    }

    /// Closes the window with its close button, and every tab in it.
    func close() {
        var button: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button) == .success,
            let button
        else { return }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }

    private static func title(of window: AXUIElement) -> String? {
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) == .success else {
            return nil
        }
        return title as? String
    }

    private static func windows(of pid: pid_t) -> [AXUIElement] {
        var list: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &list)
                == .success
        else { return [] }
        return list as? [AXUIElement] ?? []
    }
}
