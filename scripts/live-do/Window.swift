// The browser window a suite works in: a new one, raised before each request and closed at the
// end, so the pages its runs open never pile up in the user's own windows. Through
// Accessibility, which live-do needs anyway, so no new permission is asked for.
import AppKit

/// The suite's window, closed by `finish()`.
nonisolated(unsafe) var browserWindow: BrowserWindow?

struct BrowserWindow {
    let pid: pid_t
    let window: AXUIElement
    let browser: URL
    let marker: String
    /// The arguments that reach this window's Chrome: its own folder, when signed out.
    let arguments: [String]

    /// Browsers that take `--new-window`: Chrome and other Chromium browsers.
    static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "com.brave.Browser", "com.microsoft.edgemac",
    ]

    /// A new window of the default browser, or nil when that isn't a Chromium browser or no
    /// window showed up within 10 s. It opens on a page of live-do's own with a title no other
    /// window has, and only a window showing that title is taken: never a window Chrome
    /// restored, or one of the user's. `signedOut`: a Chrome with a folder of its own, so a task in a made-up
    /// app that wanders off finds none of the user's accounts.
    static func open(signedOut: Bool) -> BrowserWindow? {
        guard let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!),
            let id = Bundle(url: browser)?.bundleIdentifier, chromium.contains(id)
        else { return nil }
        // A reused Chrome profile can restore a window from the preceding task.
        let profile = profiles.appendingPathComponent(UUID().uuidString)
        let marker = "Morse suite window \(UUID().uuidString)"
        let page = folder.appendingPathComponent("window.html")
        guard (try? Data("<title>\(marker)</title>".utf8).write(to: page)) != nil else { return nil }
        let arguments =
            signedOut
            ? ["--user-data-dir=\(profile.path)", "--no-first-run", "--no-default-browser-check"] : []
        shell("/usr/bin/open", ["-na", browser.path, "--args"] + arguments + ["--new-window", page.absoluteString])
        for _ in 0..<20 {
            sleep(ms: 500)
            for running in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                let pid = running.processIdentifier
                if let mine = windows(of: pid).first(where: { title(of: $0)?.contains(marker) == true }) {
                    return BrowserWindow(pid: pid, window: mine, browser: browser, marker: marker, arguments: arguments)
                }
            }
        }
        return nil
    }

    /// Only the test browsers for this invocation share this parent.
    private static let profiles = folder.appendingPathComponent("suite-chrome-" + UUID().uuidString)

    /// Quits the signed-out Chrome.
    static func quitSignedOut() { shell("/usr/bin/pkill", ["-f", "user-data-dir=\(profiles.path)/"]) }

    /// Opens a page in a tab of this window's Chrome.
    func load(_ address: String) { shell("/usr/bin/open", ["-na", browser.path, "--args"] + arguments + [address]) }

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

    /// Over the whole of its screen but the menu bar and the Dock, so no other window beside it is seen or
    /// clicked: Morse looks at the screen, not at one window. False when it didn't take the size.
    func fill() -> Bool {
        guard let first = NSScreen.screens.first, let now = frame() else { return false }
        // Accessibility counts down from the top of the first screen, AppKit up from its bottom.
        func flipped(_ area: CGRect) -> CGRect {
            CGRect(x: area.minX, y: first.frame.maxY - area.maxY, width: area.width, height: area.height)
        }
        let middle = CGPoint(x: now.midX, y: now.midY)
        let screen = NSScreen.screens.first { flipped($0.frame).contains(middle) } ?? first
        let wanted = flipped(screen.visibleFrame)
        var (origin, size) = (wanted.origin, wanted.size)
        for _ in 0..<2 {
            guard let place = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else {
                break
            }
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, place)
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
            sleep(ms: 300)
        }
        return frame().map { $0.insetBy(dx: -8, dy: -8).contains(wanted) } ?? false
    }

    private func frame() -> CGRect? {
        var (place, extent): (CFTypeRef?, CFTypeRef?)
        var (origin, size) = (CGPoint.zero, CGSize.zero)
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &place) == .success,
            AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &extent) == .success,
            AXValueGetValue(place as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    /// Its title now: its tab's in front.
    var title: String { Self.title(of: window) ?? "" }

    /// `covered()`, once `seconds` have passed without it clearing: another session's window often leaves by itself.
    func covered(for seconds: Int) -> String? {
        var other = covered()
        for _ in 0..<seconds where other != nil {
            sleep(ms: 1000)
            other = covered()
        }
        if other == nil { raise() }
        return other
    }

    /// The app whose window floats over a good part of this one, raised or not: Morse would see that instead.
    func covered() -> String? {
        let shown = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        // One as large as a screen is a system overlay, clear but for its own controls.
        let screens = NSScreen.screens.map(\.frame.size)
        var above: [(owner: String, frame: CGRect)] = []
        for one in shown as? [[String: Any]] ?? [] {
            guard let owner = one[kCGWindowOwnerName as String] as? String,
                let bounds = one[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
            else { continue }
            guard one[kCGWindowOwnerPID as String] as? pid_t == pid, frame.width > 400 else {
                if (one[kCGWindowAlpha as String] as? Double ?? 1) > 0.1 { above.append((owner, frame)) }
                continue
            }
            // Front to back: everything so far is over the browser's window.
            return above.first {
                let shared = $0.frame.intersection(frame)
                return $0.owner != AppUnderTest.process && !screens.contains($0.frame.size)
                    && shared.width * shared.height > frame.width * frame.height * 0.1
            }?.owner
        }
        return nil
    }

    /// The names of its tabs, as Chrome lists them to Accessibility.
    func tabs() -> [String] {
        func text(_ element: AXUIElement, _ attribute: String) -> String {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
            return value as? String ?? ""
        }
        func names(_ element: AXUIElement, _ depth: Int) -> [String] {
            if text(element, kAXSubroleAttribute) == "AXTabButton" {
                let title = text(element, kAXTitleAttribute)
                return [title.isEmpty ? text(element, kAXDescriptionAttribute) : title]
            }
            var children: CFTypeRef?
            guard depth < 12,
                AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success
            else { return [] }
            return (children as? [AXUIElement] ?? []).flatMap { names($0, depth + 1) }
        }
        return names(window, 0)
    }

    /// Closes another app's windows on `folder` or a file in it: the ones the suite opened. Finder names no
    /// file for its windows, so there it's the folder's own name.
    static func close(in pid: pid_t, showing folder: URL) {
        for window in windows(of: pid) {
            let ours =
                document(of: window).map { ($0 + "/").hasPrefix(folder.path + "/") }
                ?? (title(of: window) == folder.lastPathComponent)
            if ours { close(window) }
        }
    }

    /// Whether the app's focused window is on exactly `target`: a file of a similar name may be the user's.
    static func focused(in pid: pid_t, shows target: URL) -> Bool {
        var window: CFTypeRef?
        let app = AXUIElementCreateApplication(pid)
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
            let window
        else { return false }
        let found = window as! AXUIElement
        if target.hasDirectoryPath || target == Desk.folder { return title(of: found) == target.lastPathComponent }
        return document(of: found) == target.standardizedFileURL.path
    }

    private static func document(of window: AXUIElement) -> String? {
        var file: CFTypeRef?
        AXUIElementCopyAttributeValue(window, kAXDocumentAttribute as CFString, &file)
        return (file as? String).flatMap(URL.init(string:))?.standardizedFileURL.path
    }

    /// Closes the window with its close button, and every tab in it.
    func close() { Self.close(window) }

    private static func close(_ window: AXUIElement) {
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
