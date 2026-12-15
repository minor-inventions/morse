import ApplicationServices

/// The text field with keyboard focus, in whatever app is in front.
public enum FocusedField {
    /// True when it's a password field. Asks Accessibility for the field's kind only,
    /// never its contents. Without Accessibility, with nothing focused, or with an app
    /// that doesn't answer within 50 ms, it's false.
    @MainActor
    public static func isPassword() -> Bool {
        let system = AXUIElementCreateSystemWide()
        // This runs at key-down: an app that doesn't answer mustn't hold up listening.
        AXUIElementSetMessagingTimeout(system, 0.05)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return false }
        let element = focused as! AXUIElement  // Checked by type ID above.
        var subrole: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole) == .success else {
            return false
        }
        return (subrole as? String) == (kAXSecureTextFieldSubrole as String)
    }

}
