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
        /// The label names what's clicked (the control, or the button it's in), not a page, window
        /// or group around it: Chrome's page area is named after the page, whatever is under the
        /// point.
        public var own: Bool

        public init(role: String, label: String, window: String, pid: Int32, own: Bool = true) {
            self.role = role
            self.label = label
            self.window = window
            self.pid = pid
            self.own = own
        }
    }

    /// The element of the app with `pid` at `point` (global points, top left): the app whose
    /// window gets a click there, even under a window that lets clicks through. Nil without
    /// Accessibility, for Morse itself, or when nothing answers within 50 ms.
    public static func hit(at point: CGPoint, pid: Int32) -> Hit? {
        guard AXIsProcessTrusted(), pid != getpid() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &found) == .success,
            let found = found.map({ quick($0) }), let (role, secure) = kind(of: found)
        else { return nil }
        let window = title(of: found)
        guard !secure else { return Hit(role: kAXSecureTextFieldSubrole, label: "", window: window, pid: pid) }
        // An icon or text inside a button is what's hit, but the button is what's pressed:
        // its role and name are what the rules need.
        var hit = Hit(role: role, label: name(of: found, role: role) ?? "", window: window, pid: pid)
        var named = role
        var node = element(found, kAXParentAttribute).map({ quick($0) })
        for _ in 0..<3 where !pressable.contains(hit.role) {
            guard let current = node, let (role, secure) = kind(of: current) else { break }
            if secure { return Hit(role: kAXSecureTextFieldSubrole, label: "", window: window, pid: pid) }
            if pressable.contains(role) {
                hit.role = role
                if let name = name(of: current, role: role) { (hit.label, named) = (name, role) }
            } else if hit.label.isEmpty, let name = name(of: current, role: role) {
                (hit.label, named) = (name, role)
            }
            node = element(current, kAXParentAttribute).map({ quick($0) })
        }
        hit.own = !containers.contains(named)
        return hit
    }

    /// Roles that hold others: their name says where a click is, not what it presses.
    public static let containers: Set<String> = [
        kAXApplicationRole, kAXWindowRole, kAXSheetRole, "AXWebArea", kAXScrollAreaRole, kAXSplitGroupRole,
        kAXLayoutAreaRole, kAXGroupRole, kAXUnknownRole,
    ]

    /// Roles a click presses, whatever inside them it lands on.
    static let pressable: Set<String> = ["AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton"]

    /// An element's name: its title or description, or for static text its value.
    private static func name(of element: AXUIElement, role: String) -> String? {
        string(element, kAXTitleAttribute) ?? string(element, kAXDescriptionAttribute)
            ?? (role == kAXStaticTextRole ? string(element, kAXValueAttribute) : nil)
    }

    private static func title(of element: AXUIElement) -> String {
        self.element(element, kAXWindowAttribute).map({ quick($0) }).flatMap { string($0, kAXTitleAttribute) } ?? ""
    }

    /// The same element, answering within `seconds`: a timeout is set per element, not inherited.
    private static func quick(_ element: AXUIElement, within seconds: Float = 0.05) -> AXUIElement {
        AXUIElementSetMessagingTimeout(element, seconds)
        return element
    }

    /// The focused element of the app with `pid`, as a hit: where keys go. Given 250 ms, since
    /// what it says (a password field?) decides whether typing may go ahead.
    public static func focus(pid: Int32) -> Hit? {
        guard AXIsProcessTrusted(), pid != getpid() else { return nil }
        let app = quick(AXUIElementCreateApplication(pid), within: 0.25)
        guard let focused = element(app, kAXFocusedUIElementAttribute).map({ quick($0, within: 0.25) }),
            let (role, secure) = kind(of: focused)
        else { return nil }
        let window = title(of: focused)
        let label =
            secure ? "" : string(focused, kAXTitleAttribute) ?? string(focused, kAXDescriptionAttribute) ?? ""
        return Hit(role: secure ? kAXSecureTextFieldSubrole : role, label: label, window: window, pid: pid)
    }
}
