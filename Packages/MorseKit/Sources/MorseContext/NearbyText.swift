import ApplicationServices
import Foundation

/// The text around the cursor in the focused field of the app in front, through
/// Accessibility, which Morse already has for pasting. Read once, on key down,
/// never in a password field or under the app's secure input. The text is
/// discarded once the spelling hints are extracted.
public enum NearbyText {
    /// About a screenful: enough for the names in view, cheap to scan.
    public static let mostCharacters = 6000

    /// Up to `limit` characters around the cursor (the end, in a terminal), or
    /// nil without Accessibility, without a focused text element, in a password
    /// field, or if the app doesn't answer within 50 ms per question.
    public static func read(in pid: Int32?, limit: Int = mostCharacters) -> String? {
        guard let pid, pid > 0, let element = FocusedField.current() else { return nil }
        // The user may have switched apps since the shortcut. Only the original
        // app was checked for whether it's a place where code is typed.
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid,
            ScreenReader.kind(of: element)?.secure == false
        else { return nil }
        // How long the text is, without fetching it: a terminal's scrollback can be megabytes.
        var count: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &count) == .success,
            let length = (count as? NSNumber)?.intValue, length > 0
        else { return nil }
        // A window around the cursor, mostly before it; the end when there's no cursor.
        var wanted: AXValue?
        if length > limit {
            let cursor = ScreenReader.selectedRange(of: element)?.location ?? length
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
}

extension NearbyText {
    /// A bounded pass over labels in the focused window. Only the focused field
    /// (read separately) can contribute editable text. Never descend through a
    /// password control or a node whose role we couldn't establish.
    public static func window(in pid: Int32?) -> String? {
        guard let pid, pid > 0, !Task.isCancelled, let field = FocusedField.current() else { return nil }
        var owner: pid_t = 0
        guard AXUIElementGetPid(field, &owner) == .success, owner == pid,
            ScreenReader.kind(of: field)?.secure == false,
            let root = ScreenReader.element(field, kAXWindowAttribute)
        else { return nil }

        let deadline = ContinuousClock.now + .milliseconds(100)
        var queue = [root]
        var index = 0
        var text = ""
        while index < queue.count, ContinuousClock.now < deadline, !Task.isCancelled {
            let node = queue[index]
            index += 1
            AXUIElementSetMessagingTimeout(node, 0.015)
            guard let kind = ScreenReader.kind(of: node), !kind.secure else { continue }
            let attribute = kind.role == kAXStaticTextRole ? kAXValueAttribute : kAXTitleAttribute
            if let label = ScreenReader.string(node, attribute), label.utf8.count <= 512 {
                if text.utf8.count + label.utf8.count >= 8192 { break }
                text += label + "\n"
            }
            guard queue.count < 256, kind.role != kAXStaticTextRole else { continue }
            var children: CFArray?
            for key in [kAXVisibleChildrenAttribute, kAXChildrenAttribute] {
                let status = AXUIElementCopyAttributeValues(node, key as CFString, 0, 256 - queue.count, &children)
                if status == .attributeUnsupported { continue }
                if status == .success, let nodes = children as? [AXUIElement] { queue.append(contentsOf: nodes) }
                break
            }
        }
        guard !Task.isCancelled, let current = FocusedField.current(), CFEqual(field, current),
            let window = ScreenReader.element(current, kAXWindowAttribute), CFEqual(root, window)
        else { return nil }
        return text
    }
}
