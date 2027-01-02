import ApplicationServices
import Foundation

/// A single observation of the field and labels in the window where the key went down.
public struct NearbyText: Sendable {
    package let field: String
    package let labels: String

    package init(field: String = "", labels: String = "") {
        self.field = field
        self.labels = labels
    }

    // @unchecked: AXUIElement is an immutable handle. Each reader checks focus before and after reading.
    package struct Source: @unchecked Sendable {
        let element: AXUIElement

        private func focused(in pid: Int32?) -> AXUIElement? {
            var owner: pid_t = 0
            guard let pid, pid > 0, !Task.isCancelled, let field = FocusedField.current(),
                CFEqual(element, field), AXUIElementGetPid(field, &owner) == .success, owner == pid,
                ScreenReader.kind(of: field)?.secure == false
            else { return nil }
            return field
        }

        package func read(in pid: Int32?) -> NearbyText? {
            guard let field = focused(in: pid), let text = NearbyText.aroundCursor(field),
                focused(in: pid) != nil
            else { return nil }
            return NearbyText(field: text)
        }

        package func readLabels(in pid: Int32?) -> String? {
            guard let field = focused(in: pid), let root = ScreenReader.element(field, kAXWindowAttribute)
            else { return nil }
            let labels = NearbyText.labels(in: root)
            guard let end = focused(in: pid),
                let window = ScreenReader.element(end, kAXWindowAttribute), CFEqual(root, window)
            else { return nil }
            return labels
        }
    }

    private static func aroundCursor(_ element: AXUIElement) -> String? {
        let limit = 6000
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
        guard status == .success, let value = text as? String, value.utf16.count <= limit else { return nil }
        return value
    }
    /// Read only titles and static labels outside the focused field.
    private static func labels(in root: AXUIElement) -> String {
        let deadline = ContinuousClock.now + .milliseconds(100)
        var queue = [root]
        var index = 0
        var text = ""
        while index < queue.count, ContinuousClock.now < deadline, !Task.isCancelled {
            let node = queue[index]
            index += 1
            AXUIElementSetMessagingTimeout(node, 0.015)
            guard let kind = ScreenReader.kind(of: node), !kind.secure else { continue }
            if kind.role == kAXTextFieldRole || kind.role == kAXTextAreaRole || kind.role == kAXComboBoxRole {
                continue
            }
            let attribute = kind.role == kAXStaticTextRole ? kAXValueAttribute : kAXTitleAttribute
            if let label = ScreenReader.string(node, attribute), label.utf8.count <= 512 {
                if text.utf8.count + label.utf8.count >= 8192 { break }
                text += label + "\n"
            }
            guard queue.count < 256, kind.role != kAXStaticTextRole else { continue }
            var children: CFArray?
            for key in [kAXVisibleChildrenAttribute, kAXChildrenAttribute] {
                let status = AXUIElementCopyAttributeValues(node, key as CFString, 0, 256 - queue.count, &children)
                if status == .attributeUnsupported || status == .noValue { continue }
                if status == .success, let nodes = children as? [AXUIElement] { queue.append(contentsOf: nodes) }
                break
            }
        }
        return text
    }
}
