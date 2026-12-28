import AppKit
import ApplicationServices

/// Reads apps' windows and controls through Accessibility, which Morse already holds for
/// pasting: no new permission. Never a secure field's value.
public enum ScreenReader {
    /// Roles that only group others: a click's hit never names what it presses by one of these.
    static let containers: Set<String> = [
        "AXGroup", "AXScrollArea", "AXSplitGroup", "AXLayoutArea", "AXUnknown", "AXList", "AXRow", "AXColumn",
        "AXTable", "AXOutline", "AXWebArea", "AXTabGroup", "AXToolbar",
    ]

    /// Where the front window of the app with `pid` is now.
    /// One Accessibility read; nil when there's no window or no Accessibility.
    public static func windowFrame(pid: Int32) -> CGRect? {
        focusedWindow(pid: pid).flatMap { frame(of: $0) }
    }

    /// The title of the front window of the app with `pid`, or nil.
    public static func windowTitle(pid: Int32) -> String? {
        focusedWindow(pid: pid).flatMap { string($0, kAXTitleAttribute) }
    }

    /// Opaque identity only, to bind a user-requested check to the same focused window.
    package static func focusedWindow(pid: Int32) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        return element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)
    }

    /// Chrome keeps a page's controls to itself, listing only its own buttons, until something asks
    /// the app for its role; they're there within 60 ms (measured). Asking changes nothing in other apps.
    static func wake(pid: Int32) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &role)
    }

    /// Has the app `element` is in describe its pages in full, as for VoiceOver: until then Chrome leaves out
    /// what a pop-up can do. It answers that it can't, and does. Cua Driver asks the same of apps it reads.
    package static func describeFully(_ element: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    /// Some apps mark a password in the role, others in the subrole. Ask for
    /// both in one round trip, including on the dictation shortcut path.
    package static func kind(of element: AXUIElement) -> (role: String, secure: Bool)? {
        guard let values = Attributes(element, [kAXRoleAttribute, kAXSubroleAttribute]) else { return nil }
        return kind(in: values)
    }

    static func kind(in values: Attributes) -> (role: String, secure: Bool)? {
        let role = values.string(kAXRoleAttribute)
        let secure =
            role == kAXSecureTextFieldSubrole || values.string(kAXSubroleAttribute) == kAXSecureTextFieldSubrole
        guard let role else { return secure ? (kAXSecureTextFieldSubrole, true) : nil }
        return (role, secure)
    }

    /// Read related attributes in one call. An unsupported attribute may be
    /// absent, but an interrupted read invalidates the entire observation.
    package struct Attributes {
        private let values: [String: AnyObject]

        init(values: [String: AnyObject]) { self.values = values }

        package init?(_ node: AXUIElement, _ keys: [String]) {
            var result: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node, keys as CFArray, [], &result) == .success,
                let items = result as? [AnyObject], items.count == keys.count
            else { return nil }
            var found: [String: AnyObject] = [:]
            for (key, item) in zip(keys, items) {
                if CFGetTypeID(item) == AXValueGetTypeID(), AXValueGetType(item as! AXValue) == .axError {
                    // AppKit can return .failure for an unnamed text view's description.
                    var error = AXError.success
                    guard AXValueGetValue(item as! AXValue, .axError, &error),
                        error == .attributeUnsupported || error == .noValue
                            || (error == .failure && key == kAXDescriptionAttribute)
                    else { return nil }
                } else {
                    found[key] = item
                }
            }
            values = found
        }

        var caret: Int? {
            guard let value = values[kAXSelectedTextRangeAttribute], CFGetTypeID(value) == AXValueGetTypeID() else {
                return nil
            }
            var range = CFRange()
            guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.length == 0, range.location >= 0 else {
                return nil
            }
            return range.location
        }

        package var focused: Bool { values[kAXFocusedAttribute] as? Bool == true }
        package var enabled: Bool? { values[kAXEnabledAttribute] as? Bool }
        package var number: Int? { values[kAXValueAttribute] as? Int }

        package func string(_ key: String) -> String? {
            ScreenReader.text(values[key])
        }

        package var frame: CGRect? {
            guard let position = values[kAXPositionAttribute], let size = values[kAXSizeAttribute],
                CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
            else { return nil }
            var point = CGPoint.zero
            var extent = CGSize.zero
            guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
                AXValueGetValue(size as! AXValue, .cgSize, &extent)
            else { return nil }
            return CGRect(origin: point, size: extent)
        }
    }

    /// Nil when the app doesn't say.
    static func isEnabled(_ element: AXUIElement) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &value) == .success else {
            return nil
        }
        return (value as? NSNumber)?.boolValue
    }

    static func children(of element: AXUIElement) -> [AXUIElement] { childrenRead(of: element) ?? [] }

    /// Nil when the app didn't answer, unlike an element with none.
    static func childrenRead(of element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        let read = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        if read == .cannotComplete || read == .invalidUIElement { return nil }
        return read == .success ? value as? [AXUIElement] ?? [] : []
    }

    package static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success, let value,
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)  // Checked by type ID above.
    }

    package static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return text(value)
    }

    private static func text(_ value: AnyObject?) -> String? {
        let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }

    package static func frame(of element: AXUIElement) -> CGRect? {
        Attributes(element, [kAXPositionAttribute, kAXSizeAttribute])?.frame
    }
}
