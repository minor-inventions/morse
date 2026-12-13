import ApplicationServices
import Foundation

/// The text around the cursor in the focused field of the app in front, through
/// Accessibility, which Morse already has for pasting. Read once, on key down,
/// only in code places and never in a password field or under the app's secure
/// input (the caller decides). The text goes to `NearbyNames` and is dropped.
public enum NearbyText {
    /// About a screenful: enough for the names in view, cheap to scan.
    public static let mostCharacters = 6000

    /// Up to `limit` characters around the cursor (the end, in a terminal), or
    /// nil without Accessibility, without a focused text element, in a password
    /// field, or if the app doesn't answer within 50 ms per question.
    public static func read(in pid: Int32?, limit: Int = mostCharacters) -> String? {
        guard let pid, pid > 0 else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.05)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement  // Checked by type ID above.
        AXUIElementSetMessagingTimeout(element, 0.05)
        // The user may have switched apps since the shortcut. Only the original
        // app was checked for whether it's a place where code is typed.
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return nil }
        // Never a password field, whatever the caller checked.
        var subrole: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole) == .success,
            (subrole as? String) == (kAXSecureTextFieldSubrole as String)
        {
            return nil
        }
        // How long the text is, without fetching it: a terminal's scrollback can be megabytes.
        var count: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count) == .success,
            let length = (count as? NSNumber)?.intValue, length > 0
        else { return nil }
        // A window around the cursor, mostly before it; the end when there's no cursor.
        var wanted: AXValue?
        if length > limit {
            let cursor = selection(of: element)?.location ?? length
            let start = max(0, min(cursor - limit * 3 / 4, length - limit))
            var range = CFRange(location: start, length: limit)
            wanted = AXValueCreate(.cfRange, &range)
            guard wanted != nil else { return nil }
        }
        // A switch to Ask can cancel the lookup while the app reports the length or selection.
        guard !Task.isCancelled else { return nil }
        var text: CFTypeRef?
        let status =
            if let wanted {
                AXUIElementCopyParameterizedAttributeValue(
                    element, kAXStringForRangeParameterizedAttribute as CFString, wanted, &text)
            } else {
                AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &text)
            }
        return status == .success ? text as? String : nil
    }

    private static func selection(of element: AXUIElement) -> CFRange? {
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selected) == .success,
            let selected, CFGetTypeID(selected) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selected as! AXValue, .cfRange, &range) else { return nil }  // Checked by type ID above.
        return range
    }
}
