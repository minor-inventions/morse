import ApplicationServices
import Foundation
import MorseContext
import MorseCore

/// After Morse's own steps start a page load (a link, a submit, `open` with an address, Return in
/// the address bar), the next look waits for the page to finish loading, so the planner never
/// spends a turn writing `wait`. The visual settle alone stops as soon as a spinner holds still.
///
/// What a browser says while it loads, over Accessibility. Each sign counts only when it is new
/// since the look the planner planned from, so a page that always reads as busy (aria-busy left
/// on, a spinner title) never holds up a turn.
public enum PageLoad {
    /// The longest a load is waited for. Past it the planner gets the page as it is, and is told.
    public static let longest: Duration = .seconds(10)
    static let gap: Duration = .milliseconds(100)

    public struct Signs: Sendable, Equatable {
        /// The window's title reads as loading ("Loading…", "Please wait").
        public var title = false
        /// The browser's Reload button has become Stop. Chrome keeps it "Reload" throughout (measured
        /// in Chrome 2026-12); left for browsers that rename it.
        public var stop = false
        /// The page's web area says it hasn't loaded (`AXLoaded`, WebKit and Chromium).
        public var unloaded = false
        /// The web area's `AXLoadingProgress` is under 1.
        public var progress = false
        /// The web area is busy (`AXElementBusy`: Chrome sets it while a page streams in, and for `aria-busy`).
        public var busy = false
        /// The whole window was read and holds no web area: Chrome between a new page's first
        /// answer and its first bytes. Counts only when the look had a web area in the same app.
        public var blank = false

        public init(
            title: Bool = false, stop: Bool = false, unloaded: Bool = false, progress: Bool = false,
            busy: Bool = false, blank: Bool = false
        ) {
            self.blank = blank
            self.title = title
            self.stop = stop
            self.unloaded = unloaded
            self.progress = progress
            self.busy = busy
        }

        /// A sign is on that was off at `before`. Nil `before` (another app, or no look): any sign.
        public func loading(since before: Signs?) -> Bool {
            let was = before ?? Signs()
            return (title && !was.title) || (stop && !was.stop) || (unloaded && !was.unloaded)
                || (progress && !was.progress) || (busy && !was.busy) || (blank && before?.blank == false)
        }

        /// Signs from what a look already holds: its window title and the Stop button among its
        /// controls. The web area's own signs need `PageLoad.read`.
        init(window: String?, controls: [AppControl]) {
            title = PageLoad.titleLoads(window)
            stop = controls.contains { $0.role == "button" && PageLoad.isStop($0.label) }
            // Unknown: never a reason to wait.
            blank = true
        }
    }

    /// How a wait for a page went: how long it took, and whether the page finished in time.
    public struct Waited: Sendable, Equatable {
        public var took: Duration
        public var loaded: Bool

        public init(took: Duration, loaded: Bool) {
            self.took = took
            self.loaded = loaded
        }
    }

    /// Waits while a sign that is new since `before` stays on, reading every `gap`, at most
    /// `cap`. Nil when nothing was loading at the first read, or it couldn't be read: the visual
    /// settle has already done its part. A read that fails mid-wait (a password came up, the
    /// window went) ends it as loaded: the next look decides what can be seen.
    public static func wait(
        since before: Signs?, clock: any Sleeper, cap: Duration = longest, read: () async -> Signs?
    ) async -> Waited? {
        let start = clock.now
        guard !Task.isCancelled, let first = await read(), first.loading(since: before) else { return nil }
        while clock.now - start < cap {
            let left = cap - (clock.now - start)
            do { try await clock.sleep(for: min(gap, left)) } catch { return nil }
            guard !Task.isCancelled else { return nil }
            guard let now = await read(), now.loading(since: before) else {
                return Waited(took: clock.now - start, loaded: true)
            }
        }
        return Waited(took: clock.now - start, loaded: false)
    }

    /// "Loading", "Loading…", "Please wait": a title that says the page isn't there yet.
    static func titleLoads(_ title: String?) -> Bool {
        guard let title = title?.lowercased().trimmingCharacters(in: .whitespaces), !title.isEmpty else { return false }
        if title.hasPrefix("please wait") || title.contains("loading…") || title.contains("loading...") { return true }
        guard title.hasPrefix("loading") else { return false }
        // "Loading — Shop" or "Loading", not "Loading dock supplies".
        let after = title.dropFirst("loading".count).first { $0 != " " }
        return after.map { !$0.isLetter && !$0.isNumber } ?? true
    }

    /// Chrome's and Safari's Reload button while a page loads: "Stop", "Stop loading this page".
    static func isStop(_ label: String?) -> Bool {
        guard let label = label?.lowercased() else { return false }
        return label == "stop" || label.hasPrefix("stop loading") || label.hasPrefix("stop —")
    }

    /// The signs in the focused window of the app with `pid`, or nil without Accessibility or a
    /// window. Reads only roles, button labels, the window title and the web area's load state:
    /// nothing inside the page is visited, and none of it is kept or logged.
    public static func read(pid: Int32, deadline: Duration = .milliseconds(80)) -> Signs? {
        guard pid != getpid(), let window = ScreenReader.focusedWindow(pid: pid) else { return nil }
        var signs = Signs()
        signs.title = titleLoads(ScreenReader.string(window, kAXTitleAttribute))
        let ends = ContinuousClock.now.advanced(by: deadline)
        var queue = [window]
        var visited = 0
        var page = false
        while !queue.isEmpty, visited < 400, ContinuousClock.now < ends {
            let element = queue.removeFirst()
            visited += 1
            guard let role = ScreenReader.string(element, kAXRoleAttribute) else { continue }
            switch role {
            case "AXWebArea":
                // The top page only; never inside it.
                guard !page else { continue }
                page = true
                if (value(element, "AXLoaded") as? Bool) == false { signs.unloaded = true }
                if let progress = value(element, "AXLoadingProgress") as? Double, progress < 1 { signs.progress = true }
                if (value(element, "AXElementBusy") as? Bool) == true { signs.busy = true }
                continue
            case "AXButton":
                let label =
                    ScreenReader.string(element, kAXDescriptionAttribute)
                    ?? ScreenReader.string(element, kAXTitleAttribute)
                if isStop(label) { signs.stop = true }
                continue
            // Tabs, fields and menus hold no load state.
            case "AXTabGroup", "AXTextField", "AXSecureTextField", "AXTextArea", "AXComboBox", "AXMenuBar", "AXMenu":
                continue
            default:
                queue += children(of: element)
            }
        }
        // Only a walk that saw the whole window can say there's no page.
        signs.blank = !page && queue.isEmpty
        return signs
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        (value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }
}
