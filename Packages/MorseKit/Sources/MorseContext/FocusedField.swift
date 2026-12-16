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

    static func current() -> AXUIElement? {
        // At key-down neither the system nor the focused app may hold up listening.
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.05)
        guard let field = ScreenReader.element(system, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(field, 0.05)
        return field
    }
}
