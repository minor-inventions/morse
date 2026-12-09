import AppKit
import ApplicationServices
import MorseCore

/// Reads the front window through Accessibility, which Morse already holds for pasting:
/// no new permission (docs/adr/0025-morse-looks-at-the-screen-only-when-asked-access.md).
/// One look per assistant question, started when the question starts, held in memory for
/// that one turn. Never a secure field's value, anywhere in the tree.
public enum ScreenReader {
    /// Roles whose text is the window's content, read from their value.
    static let textRoles: Set<String> = ["AXStaticText", "AXTextField", "AXTextArea", "AXHeading", "AXLink", "AXCell"]
    /// Roles that only group others: walked through, not listed.
    static let containers: Set<String> = [
        "AXGroup", "AXScrollArea", "AXSplitGroup", "AXLayoutArea", "AXUnknown", "AXList", "AXRow", "AXColumn",
        "AXTable", "AXOutline", "AXWebArea", "AXTabGroup", "AXToolbar",
    ]

    /// The front window of `front`, walked breadth-first until `Screen.Limits` (time,
    /// elements, characters), then whatever was read. Nil without Accessibility or a window.
    /// Blocks for up to the walk's time limit: run it off the main thread.
    public static func read(_ front: FrontApp, deadline limit: Duration = Screen.Limits.walk) -> Screen? {
        guard let pid = front.pid, AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        guard let window = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute) else {
            return nil
        }
        let ends = ContinuousClock.now.advanced(by: limit)
        var screen = Screen(app: front.name, title: string(window, kAXTitleAttribute), window: frame(of: window))
        var queue = [window]
        var characters = 0
        while !queue.isEmpty {
            guard ContinuousClock.now < ends, screen.elements.count < Screen.Limits.elements,
                characters < Screen.Limits.characters
            else {
                screen.cut = true
                break
            }
            let element = queue.removeFirst()
            let role = string(element, kAXRoleAttribute) ?? ""
            if let label = label(of: element, role: role) {
                screen.elements.append(
                    Screen.Element(
                        id: screen.elements.count + 1, role: String(role.dropFirst(2)), label: label,
                        frame: frame(of: element) ?? .zero))
                characters += label.count
            }
            // Secure fields have nothing worth walking into, and their value is never read.
            if role == "AXSecureTextField" || string(element, kAXSubroleAttribute) == kAXSecureTextFieldSubrole {
                continue
            }
            queue += children(of: element)
        }
        return screen.limited()
    }

    /// What an element says, or nil for one that only holds others. Never a secure field's value.
    static func label(of element: AXUIElement, role: String) -> String? {
        if role == "AXSecureTextField" || string(element, kAXSubroleAttribute) == kAXSecureTextFieldSubrole {
            return "(password field)"
        }
        let title = string(element, kAXTitleAttribute) ?? ""
        let description = string(element, kAXDescriptionAttribute) ?? ""
        let value = textRoles.contains(role) ? string(element, kAXValueAttribute) ?? "" : ""
        let parts = [title, description, value].filter { !$0.isEmpty }
        if parts.isEmpty || (containers.contains(role) && value.isEmpty && title.isEmpty) { return nil }
        // "Save" twice (title and description) is said once.
        var seen: [String] = []
        for part in parts where !seen.contains(part) { seen.append(part) }
        return seen.joined(separator: " — ")
    }

    /// Where the front window of the app with `pid` is now, for marks to follow it (ADR 0028).
    /// One Accessibility read; nil when there's no window or no Accessibility.
    public static func windowFrame(pid: Int32) -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        guard let window = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute) else {
            return nil
        }
        return frame(of: window)
    }

    static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
            let children = value as? [AXUIElement]
        else { return [] }
        return children
    }

    static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success, let value,
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)  // Checked by type ID above.
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
            AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
            let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &point)  // Checked by type ID above.
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: point, size: extent)
    }
}
