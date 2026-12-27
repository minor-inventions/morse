import AppKit
import ApplicationServices

/// Another app's windows through Accessibility, which Morse already has for pasting: each
/// window's title and the file or folder it shows, raising one, and noticing when its focused
/// window changes. No AppleScript, so no Automation prompt. Nothing read is kept or logged.
@MainActor
public enum AppWindows {
    /// One window: its title and `AXDocument` (a terminal tab's working folder, an editor's file).
    public struct Window {
        let element: AXUIElement
        public let title: String?
        public let document: URL?
    }

    /// The app's standard windows, front to back. Empty without Accessibility or if the app
    /// doesn't answer within 100 ms per question.
    public static func windows(of pid: pid_t) -> [Window] {
        let app = element(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
            let list = value as? [AXUIElement]
        else { return [] }
        return list.map(window)
    }

    /// The app's focused window, or nil.
    public static func focused(of pid: pid_t) -> Window? {
        let app = element(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return window(value as! AXUIElement)  // Checked by type ID above.
    }

    /// Brings `app` forward with `window` on top of its others, un-minimizing it. Returns
    /// whether the app came forward.
    @discardableResult
    public static func raise(_ window: Window?, of app: NSRunningApplication) -> Bool {
        if let window {
            AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        }
        return activate(app)
    }

    /// Brings `app` forward. Accessibility's frontmost flag first: since macOS 14 an app in the
    /// background can't always pull another forward with `activate()`.
    @discardableResult
    public static func activate(_ app: NSRunningApplication) -> Bool {
        if app.isHidden { app.unhide() }
        let viaAccessibility =
            AXUIElementSetAttributeValue(
                element(app.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success
        return app.activate() || viaAccessibility
    }

    private static func element(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        return app
    }

    private static func window(_ element: AXUIElement) -> Window {
        AXUIElementSetMessagingTimeout(element, 0.1)
        func string(_ attribute: String) -> String? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
            return value as? String
        }
        let document = string(kAXDocumentAttribute).flatMap(URL.init(string:)).flatMap { $0.isFileURL ? $0 : nil }
        return Window(element: element, title: string(kAXTitleAttribute), document: document)
    }
}

/// Calls `changed` when one app's focused window changes (another window of it comes to the
/// front, or its title changes), through an Accessibility observer: no polling. Stops when
/// released.
@MainActor
public final class FocusedWindowWatch {
    public let pid: pid_t
    // Read again only in deinit, which may run off the main actor; both calls there are thread-safe.
    nonisolated(unsafe) private var observer: AXObserver?
    nonisolated(unsafe) private let app: AXUIElement
    private let changed: @MainActor () -> Void
    nonisolated private static let notifications = [
        kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
    ]

    public init?(pid: pid_t, changed: @escaping @MainActor () -> Void) {
        self.pid = pid
        self.changed = changed
        app = AXUIElementCreateApplication(pid)
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            let watch = Unmanaged<FocusedWindowWatch>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { watch.changed() }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let created else { return nil }
        observer = created
        let context = Unmanaged.passUnretained(self).toOpaque()
        var added = false
        for name in Self.notifications {
            added = AXObserverAddNotification(created, app, name as CFString, context) == .success || added
        }
        guard added else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
    }

    deinit {
        guard let observer else { return }
        for name in Self.notifications { AXObserverRemoveNotification(observer, app, name as CFString) }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }
}
