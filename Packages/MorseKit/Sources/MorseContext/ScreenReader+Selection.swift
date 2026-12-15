import ApplicationServices
import Foundation
import MorseCore

extension ScreenReader {
    package static func selectedRange(of element: AXUIElement) -> CFRange? {
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selected) == .success,
            let selected, CFGetTypeID(selected) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(selected as! AXValue, .cfRange, &range), range.location >= 0,
            range.length >= 0, range.location <= Int.max - range.length
        else { return nil }
        return range
    }

    /// A short selection in the same visible window, only while the user is asking.
    /// Fetch one bounded range, never a field's entire value or the clipboard.
    static func selection(in app: AXUIElement, window: AXUIElement) -> Screen.Element? {
        guard let field = element(app, kAXFocusedUIElementAttribute),
            let owner = element(field, kAXWindowAttribute), CFEqual(owner, window),
            let kind = kind(of: field), !kind.secure, textRoles.contains(kind.role),
            var range = selectedRange(of: field), range.length > 0
        else { return nil }
        range.length = min(range.length, Screen.Limits.perLabel)
        guard let requested = AXValueCreate(.cfRange, &range) else { return nil }
        var bounds: CFTypeRef?
        var rect = CGRect.zero
        guard
            AXUIElementCopyParameterizedAttributeValue(
                field, kAXBoundsForRangeParameterizedAttribute as CFString, requested, &bounds) == .success,
            let bounds, CFGetTypeID(bounds) == AXValueGetTypeID(),
            AXValueGetValue(bounds as! AXValue, .cgRect, &rect), !rect.isEmpty
        else { return nil }
        var value: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                field, kAXStringForRangeParameterizedAttribute as CFString, requested, &value) == .success,
            let text = value as? String
        else { return nil }
        let label = text.prefix(Screen.Limits.perLabel).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !label.isEmpty else { return nil }
        return .init(id: 0, role: "UserFocus", label: label, frame: rect)
    }
}
