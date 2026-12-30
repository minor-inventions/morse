import ApplicationServices
import Foundation

/// An insertion point, never a whole field value. AX ranges count UTF-16 units.
@MainActor
public struct DictationCursor {
    let field: AXUIElement
    let offset: Int

    public func follows(_ start: Self, text: String, app: FrontApp) -> Bool {
        guard CFEqual(start.field, field), offset >= start.offset, offset - start.offset == text.utf16.count,
            safe(app), let wanted = range(start.offset, offset - start.offset)
        else { return false }
        var result: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                field, kAXStringForRangeParameterizedAttribute as CFString,
                wanted, &result) == .success, let actual = result as? String
        else { return false }
        return actual.utf16.elementsEqual(text.utf16)
    }

    /// The last `count` UTF-16 units before the cursor, fewer near the field's start. Nil when the field doesn't say.
    public func textBefore(_ count: Int) -> String? {
        let start = max(0, offset - count)
        guard offset > 0, let wanted = range(start, offset - start) else { return nil }
        var result: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                field, kAXStringForRangeParameterizedAttribute as CFString, wanted, &result) == .success,
            let text = result as? String, text.utf16.count == offset - start
        else { return nil }
        return text
    }

    /// No simulated backspaces or global undo. Write only a verified selection.
    public func replace(_ original: String, with revised: String, app: FrontApp) -> Bool {
        let count = original.utf16.count
        let start = offset - count
        var settable = DarwinBoolean(false)
        guard start >= 0,
            AXUIElementIsAttributeSettable(field, kAXSelectedTextAttribute as CFString, &settable) == .success,
            settable.boolValue, let selection = range(start, count), let caret = range(offset, 0),
            safe(app), selected(offset, 0), select(selection)
        else { return false }
        var value: CFTypeRef?
        guard safe(app), selected(start, count),
            AXUIElementCopyAttributeValue(field, kAXSelectedTextAttribute as CFString, &value) == .success,
            let text = value as? String, text.utf16.elementsEqual(original.utf16),
            safe(app), selected(start, count),
            AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, revised as CFString) == .success
        else {
            if selected(start, count) { _ = select(caret) }
            return false
        }
        return true
    }

    /// The `count` UTF-16 units after the cursor, fewer near the field's end, while the field still has focus.
    public func textAfter(_ count: Int, app: FrontApp) -> String? {
        var total: CFTypeRef?
        guard safe(app),
            AXUIElementCopyAttributeValue(field, kAXNumberOfCharactersAttribute as CFString, &total) == .success,
            let total = total as? Int, total > offset, let wanted = range(offset, min(count, total - offset))
        else { return nil }
        var text: CFTypeRef?
        guard
            AXUIElementCopyParameterizedAttributeValue(
                field, kAXStringForRangeParameterizedAttribute as CFString, wanted, &text) == .success
        else { return nil }
        return text as? String
    }

    private func safe(_ app: FrontApp) -> Bool {
        var pid: pid_t = 0
        guard AXUIElementGetPid(field, &pid) == .success, pid == app.pid,
            FrontApp.current()?.pid == pid, !SecureInput.isSecret(front: app),
            let current = FocusedField.current(), CFEqual(current, field),
            ScreenReader.kind(of: field)?.secure == false
        else { return false }
        return true
    }

    private func selected(_ start: Int, _ length: Int) -> Bool {
        guard let range = ScreenReader.selectedRange(of: field) else { return false }
        return range.location == start && range.length == length
    }

    private func select(_ value: AXValue) -> Bool {
        AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    private func range(_ start: Int, _ length: Int) -> AXValue? {
        var range = CFRange(location: start, length: length)
        return AXValueCreate(.cfRange, &range)
    }
}
