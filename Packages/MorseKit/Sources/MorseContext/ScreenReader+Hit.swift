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
        var naming = Naming(role: role, name: name(of: found, role: role), window: window, pid: pid)
        var node = element(found, kAXParentAttribute).map({ quick($0) })
        for _ in 0..<3 where !naming.done {
            guard let current = node, let (role, secure) = kind(of: current) else { break }
            if secure { return Hit(role: kAXSecureTextFieldSubrole, label: "", window: window, pid: pid) }
            naming.parent(role: role, name: name(of: current, role: role))
            node = element(current, kAXParentAttribute).map({ quick($0) })
        }
        return naming.hit
    }

    /// Names a hit from the element under the point up through its parents. An icon or text
    /// inside a button is what's hit, but the button is what's pressed: its role and name are
    /// what the rules need. A name borrowed from a page, window or group around the point
    /// isn't the hit's own.
    struct Naming {
        private(set) var hit: Hit
        /// Done once the hit is something a click presses.
        var done: Bool { ScreenReader.pressable.contains(hit.role) }

        init(role: String, name: String?, window: String, pid: Int32) {
            hit = Hit(role: role, label: name ?? "", window: window, pid: pid, own: Self.own(role, name))
        }

        mutating func parent(role: String, name: @autoclosure () -> String?) {
            if ScreenReader.pressable.contains(role) {
                hit.role = role
                if let name = name() { (hit.label, hit.own) = (name, true) }
            } else if hit.label.isEmpty, let name = name() {
                (hit.label, hit.own) = (name, Self.own(role, name))
            }
        }

        private static func own(_ role: String, _ name: String?) -> Bool {
            name == nil || !ScreenReader.surroundings.contains(role)
        }
    }

    /// Roles whose name says where a click is, not what it presses: a page, a window, a group,
    /// a list, a row. Chrome answers a point with its last answer when the point lies inside
    /// it, so after a query on a page's main group (or a row), a query on the Send button in it
    /// can get the group (or the row) back: such a name never clears a click.
    static let surroundings: Set<String> = containers.union([
        kAXApplicationRole, kAXWindowRole, kAXSheetRole, kAXSplitGroupRole, kAXLayoutAreaRole,
    ])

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

    /// The address bar of the app with `pid`: the focused field when it sits in its window's
    /// toolbar, as a browser's address bar does, not in a web page or a sheet. Read up to the
    /// window; anything unreadable on the way is `unreadable`, never `elsewhere`.
    public static func addressBar(pid: Int32) -> AddressBar {
        guard AXIsProcessTrusted(), pid != getpid() else { return .unreadable }
        let app = quick(AXUIElementCreateApplication(pid), within: 0.25)
        guard let focused = element(app, kAXFocusedUIElementAttribute).map({ quick($0, within: 0.25) }) else {
            return .unreadable
        }
        var node: AXUIElement? = focused
        var roles: [String] = []
        while let current = node {
            guard roles.count < Self.deepestBar, let (role, secure) = kind(of: current) else { return .unreadable }
            if secure { return .elsewhere }
            roles.append(role)
            node = role == kAXWindowRole ? nil : element(current, kAXParentAttribute).map({ quick($0) })
        }
        guard roles.last == kAXWindowRole else { return .unreadable }
        guard inBar(roles) else { return .elsewhere }
        // Untrimmed, and empty only when the field says it holds nothing.
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(focused, kAXValueAttribute as CFString, &value) {
        case .success: return (value as? String).map { .holding($0) } ?? .unreadable
        case .noValue: return .holding("")
        default: return .unreadable
        }
    }

    /// How far above the focused field its window may be.
    static let deepestBar = 30

    /// `roles` from the focused element up: a text field in a toolbar, with no web area or
    /// sheet before the window.
    static func inBar(_ roles: [String]) -> Bool {
        guard let field = roles.first, ["AXTextField", "AXComboBox"].contains(field), roles.last == kAXWindowRole
        else { return false }
        return roles.contains(kAXToolbarRole) && !roles.contains("AXWebArea") && !roles.contains(kAXSheetRole)
    }
}

/// What has focus in a browser, as far as its address bar goes.
public enum AddressBar: Equatable, Sendable {
    /// The address bar has focus and holds this text, untrimmed.
    case holding(String)
    /// Focus is readably somewhere else: a page, a sheet, a password field.
    case elsewhere
    /// Accessibility couldn't say, or the app isn't the default browser.
    case unreadable
}
