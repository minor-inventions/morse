import AppKit
import ApplicationServices

extension ScreenReader {
    /// What a click at a screen point would land on, as the safety gate needs it: never a
    /// password field's text.
    public struct Hit: Sendable, Equatable {
        /// The Accessibility role: "AXButton".
        public var role: String
        /// Its title or description, or the nearest labelled ancestor's: "Send". Empty when
        /// there's none, and always for a password field.
        public var label: String
        /// The title of its window.
        public var window: String
        public var pid: Int32

        public init(role: String, label: String, window: String, pid: Int32) {
            self.role = role
            self.label = label
            self.window = window
            self.pid = pid
        }
    }

    /// The element at `point` (global points, top left), or nil without Accessibility or when
    /// nothing answers within 50 ms. Morse's own windows are never read.
    public static func hit(at point: CGPoint) -> Hit? {
        guard AXIsProcessTrusted() else { return nil }
        let desktop = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(desktop, 0.05)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(desktop, Float(point.x), Float(point.y), &found) == .success,
            let found
        else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(found, &pid) == .success, pid != getpid(),
            let (role, secure) = kind(of: found)
        else { return nil }
        let window = element(found, kAXWindowAttribute).flatMap { string($0, kAXTitleAttribute) } ?? ""
        guard !secure else { return Hit(role: kAXSecureTextFieldSubrole, label: "", window: window, pid: pid) }
        // An icon inside a button often has no name: its button does.
        var label = ""
        var node: AXUIElement? = found
        for _ in 0..<3 {
            guard let current = node else { break }
            let name = string(current, kAXTitleAttribute) ?? string(current, kAXDescriptionAttribute)
            if let name {
                label = name
                break
            }
            node = element(current, kAXParentAttribute)
        }
        return Hit(role: role, label: label, window: window, pid: pid)
    }

    /// The focused element of the app with `pid`, as a hit: where keys go.
    public static func focus(pid: Int32) -> Hit? {
        guard AXIsProcessTrusted(), pid != getpid() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        guard let focused = element(app, kAXFocusedUIElementAttribute), let (role, secure) = kind(of: focused)
        else { return nil }
        let window = element(focused, kAXWindowAttribute).flatMap { string($0, kAXTitleAttribute) } ?? ""
        let label =
            secure ? "" : string(focused, kAXTitleAttribute) ?? string(focused, kAXDescriptionAttribute) ?? ""
        return Hit(role: secure ? kAXSecureTextFieldSubrole : role, label: label, window: window, pid: pid)
    }
}
