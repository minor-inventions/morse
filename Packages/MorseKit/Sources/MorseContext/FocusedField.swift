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

    /// Whether the focused element takes typing: a text field, a text area (a terminal, a
    /// web page's text box), a combo box or a search field. False when nothing is focused,
    /// or what is can't be typed into (a page being read, a list in Finder): a woken
    /// request then goes to the assistant (docs/adr/0024-the-way-a-request-starts-decides-dictation-or-as.md).
    /// Nil when Morse can't tell (no Accessibility, no answer within 50 ms), which the
    /// router counts as a field. Asks for roles only, never contents.
    @MainActor
    public static func isEditable() -> Bool? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.05)
        var focused: CFTypeRef?
        switch AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) {
        case .success: break
        case .noValue, .attributeUnsupported: return false
        default: return nil
        }
        guard let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let element = focused as! AXUIElement  // Checked by type ID above.
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success else {
            return nil
        }
        if editableRoles.contains(role as? String ?? "") { return true }
        // Something else that holds a text selection and takes a new value: a custom text view.
        var settable = DarwinBoolean(false)
        var range: CFTypeRef?
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success
            && settable.boolValue
            && AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success
    }

    static let editableRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
}
