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
            let found = found.map({ quick($0) }), let (role, secure) = pressed(found)
        else { return nil }
        let window = title(of: found)
        guard !secure else { return Hit(role: kAXSecureTextFieldSubrole, label: "", window: window, pid: pid) }
        var naming = Naming(role: role, name: name(of: found, role: role), window: window, pid: pid)
        var node = element(found, kAXParentAttribute).map({ quick($0) })
        for _ in 0..<3 where !naming.done {
            guard let current = node, let (role, secure) = pressed(current) else { break }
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
    static let pressable: Set<String> = [
        "AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXSwitch",
    ]

    /// `kind`, with a switch told from a checkbox: macOS and Chrome give one the checkbox's role.
    private static func pressed(_ element: AXUIElement) -> (role: String, secure: Bool)? {
        guard let found = kind(of: element) else { return nil }
        let isSwitch = found.role == "AXCheckBox" && string(element, kAXSubroleAttribute) == "AXSwitch"
        return isSwitch ? ("AXSwitch", found.secure) : found
    }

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
            let (role, secure) = pressed(focused)
        else { return nil }
        let window = title(of: focused)
        let label =
            secure ? "" : string(focused, kAXTitleAttribute) ?? string(focused, kAXDescriptionAttribute) ?? ""
        return Hit(role: secure ? kAXSecureTextFieldSubrole : role, label: label, window: window, pid: pid)
    }

    /// The very element that has focus, to tell whether it's still the same one.
    package struct Focus: Equatable, @unchecked Sendable {
        // @unchecked: both are constants, and an AXUIElement may be used from any thread.
        let element: AXUIElement
        package let secure: Bool
        /// The frame of the window it's in.
        package let window: CGRect?

        package init(_ element: AXUIElement, secure: Bool, window: CGRect? = nil) {
            (self.element, self.secure, self.window) = (element, secure, window)
        }
        package static func == (a: Self, b: Self) -> Bool {
            CFEqual(a.element, b.element) && a.secure == b.secure && a.window == b.window
        }
    }

    package static func focusNow(pid: Int32) -> Focus? {
        guard AXIsProcessTrusted(), pid != getpid() else { return nil }
        let app = quick(AXUIElementCreateApplication(pid), within: 0.25)
        guard let focused = element(app, kAXFocusedUIElementAttribute).map({ quick($0, within: 0.25) }),
            let (_, secure) = kind(of: focused)
        else { return nil }
        return Focus(
            focused, secure: secure,
            window: self.element(focused, kAXWindowAttribute).flatMap { frame(of: quick($0, within: 0.25)) })
    }

    /// The text in the focused element of the app with `pid`, untrimmed, or nil when it has
    /// none Accessibility can read. A password field's is never read.
    public static func focusedText(pid: Int32) -> String? {
        guard AXIsProcessTrusted(), pid != getpid() else { return nil }
        let app = quick(AXUIElementCreateApplication(pid), within: 0.25)
        guard let focused = element(app, kAXFocusedUIElementAttribute).map({ quick($0, within: 0.25) }),
            let (_, secure) = kind(of: focused), !secure
        else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused, kAXValueAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    /// Whether the focused element of the app with `pid` is a multi-line field holding text,
    /// all of it selected: what's typed next replaces it.
    public static func focusSelectsAll(pid: Int32) -> Bool {
        guard AXIsProcessTrusted(), pid != getpid() else { return false }
        let app = quick(AXUIElementCreateApplication(pid), within: 0.25)
        guard let focused = element(app, kAXFocusedUIElementAttribute).map({ quick($0, within: 0.25) }),
            let (role, secure) = kind(of: focused), role == kAXTextAreaRole, !secure
        else { return false }
        var count: CFTypeRef?
        var selected: CFTypeRef?
        var range = CFRange()
        guard AXUIElementCopyAttributeValue(focused, kAXNumberOfCharactersAttribute as CFString, &count) == .success,
            let length = (count as? NSNumber)?.intValue, length > 0,
            AXUIElementCopyAttributeValue(focused, kAXSelectedTextRangeAttribute as CFString, &selected) == .success,
            let selected, CFGetTypeID(selected) == AXValueGetTypeID(),
            AXValueGetValue(selected as! AXValue, .cfRange, &range)  // Checked by type ID above.
        else { return false }
        return range.location == 0 && range.length >= length
    }
    /// Where the caret is in the focused field of the app with `pid`, for the companion
    /// cursor to park beside: global points, top-left origin. Reads the selection's place
    /// only, never the text. `secure` is true for a password field, whose caret isn't read.
    public static func caret(pid: Int32) -> (secure: Bool, caret: CGRect?) {
        guard AXIsProcessTrusted(), pid != getpid() else { return (false, nil) }
        let app = quick(AXUIElementCreateApplication(pid), within: 0.1)
        guard let focused = element(app, kAXFocusedUIElementAttribute).map({ quick($0, within: 0.1) }),
            let (_, secure) = kind(of: focused)
        else { return (false, nil) }
        if secure { return (true, nil) }
        var selected: CFTypeRef?
        var range = CFRange()
        guard AXUIElementCopyAttributeValue(focused, kAXSelectedTextRangeAttribute as CFString, &selected) == .success,
            let selected, CFGetTypeID(selected) == AXValueGetTypeID(),
            AXValueGetValue(selected as! AXValue, .cfRange, &range)  // Checked by type ID above.
        else { return (false, nil) }
        // An empty range has no bounds in many apps: measure the character before it.
        let tries =
            [CFRange(location: range.location + range.length, length: 0)]
            + (range.location + range.length > 0
                ? [CFRange(location: range.location + range.length - 1, length: 1)] : [])
        for var place in tries {
            guard let value = AXValueCreate(.cfRange, &place) else { continue }
            var bounds: CFTypeRef?
            guard
                AXUIElementCopyParameterizedAttributeValue(
                    focused, kAXBoundsForRangeParameterizedAttribute as CFString, value, &bounds) == .success,
                let bounds, CFGetTypeID(bounds) == AXValueGetTypeID()
            else { continue }
            var rect = CGRect.zero
            // Checked by type ID above.
            guard AXValueGetValue(bounds as! AXValue, .cgRect, &rect), rect.height > 0 else { continue }
            // The character before the caret: the caret is at its trailing edge.
            if place.length == 1 { rect = CGRect(x: rect.maxX, y: rect.minY, width: 1, height: rect.height) }
            return (false, rect)
        }
        return (false, nil)
    }
}
