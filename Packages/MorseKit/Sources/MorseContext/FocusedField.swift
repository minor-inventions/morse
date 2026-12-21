import ApplicationServices

/// The text field with keyboard focus, in whatever app is in front.
public enum FocusedField {
    /// True when it's a password field. Asks Accessibility for the field's kind only,
    /// never its contents. Without Accessibility, with nothing focused, or with an app
    /// that doesn't answer within 50 ms, it's false.
    @MainActor
    public static func isPassword() -> Bool {
        guard let field = current() else { return false }
        return ScreenReader.kind(of: field)?.secure == true
    }

    /// The same for the field focused in one app, in front or not.
    public static func isPassword(in pid: Int32) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        guard let field = ScreenReader.element(app, kAXFocusedUIElementAttribute) else { return false }
        AXUIElementSetMessagingTimeout(field, 0.05)
        return ScreenReader.kind(of: field)?.secure == true
    }

    /// Distinguish "nothing focused" from an app that didn't answer. Use the
    /// same role/subrole read that checks passwords, without reading field text.
    public enum Focus: Equatable, Sendable {
        case missing, unknown, password, role(String)
    }

    /// A visual answer needs only the role, never a caret or the contents.
    @MainActor public static func focusKind() -> Focus {
        let (field, error) = focusedElement()
        guard let field else { return error == .noValue ? .missing : .unknown }
        guard let kind = ScreenReader.kind(of: field) else { return .unknown }
        return kind.secure ? .password : .role(kind.role)
    }

    @MainActor public static func destination() -> (focus: Focus, cursor: DictationCursor?) {
        let (field, error) = focusedElement()
        guard let field else { return (error == .noValue ? .missing : .unknown, nil) }
        guard
            let values = ScreenReader.Attributes(
                field, [kAXRoleAttribute, kAXSubroleAttribute, kAXSelectedTextRangeAttribute]),
            let kind = ScreenReader.kind(in: values)
        else {
            // A nonstandard editor may reject the range query. Still check the password independently.
            guard let kind = ScreenReader.kind(of: field) else { return (.unknown, nil) }
            return (kind.secure ? .password : .role(kind.role), nil)
        }
        if kind.secure { return (.password, nil) }
        guard [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(kind.role),
            let caret = values.caret
        else { return (.role(kind.role), nil) }
        return (.role(kind.role), DictationCursor(field: field, offset: caret))
    }

    static func current() -> AXUIElement? { focusedElement().0 }

    private static func focusedElement() -> (AXUIElement?, AXError) {
        // At key-down neither the system nor the focused app may hold up listening.
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.05)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value)
        guard error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return (nil, error)
        }
        let field = value as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.05)
        return (field, error)
    }
}
