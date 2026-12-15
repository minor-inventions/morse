import AppKit
import MorseContext

// @unchecked: Immutable AX handles collected off-main, passed back once and accessed on MainActor.
struct ControlNodes: @unchecked Sendable {
    let window: AXUIElement
    let title: String
    let frame: CGRect
    let targets: [ControlTarget]
    private let handles: [AXUIElement]
    let containsProtectedField: Bool

    static func value(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
        var object: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, key as CFString, &object) == .success else { return nil }
        return object
    }

    static func secure(_ node: AXUIElement) -> Bool {
        ScreenReader.string(node, kAXRoleAttribute) == "AXSecureTextField"
            || ScreenReader.string(node, kAXSubroleAttribute) == kAXSecureTextFieldSubrole
    }

    static func checked(_ node: AXUIElement) -> Bool? {
        switch value(node, kAXValueAttribute) as? Int {
        case 0: false
        case 1: true
        default: nil
        }
    }

    static func selection(_ node: AXUIElement) -> NSRange? {
        guard let object = value(node, kAXSelectedTextRangeAttribute),
            CFGetTypeID(object) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(object as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0,
            range.location < Int.max - 4000
        else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    static func isFocused(_ node: AXUIElement, pid: Int32) -> Bool {
        guard !secure(node), value(node, kAXFocusedAttribute) as? Bool == true,
            let focused = ScreenReader.element(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute)
        else { return false }
        return CFEqual(node, focused)
    }

    struct PressState: Equatable {
        let selected: Bool?
        let expanded: Bool?
        static let unknown = Self(selected: nil, expanded: nil)

        func confirmed(by after: Self) -> Bool {
            if selected == false && after.selected == true { return true }
            if let expanded, let new = after.expanded { return expanded != new }
            return false
        }
    }

    static func pressState(_ node: AXUIElement) -> PressState {
        PressState(
            selected: value(node, kAXSelectedAttribute) as? Bool,
            expanded: value(node, kAXExpandedAttribute) as? Bool)
    }

    static func role(of node: AXUIElement) -> ControlTarget.Role? {
        guard let raw = ScreenReader.string(node, kAXRoleAttribute) else { return nil }
        return ControlTarget.Role(accessibility: raw)
    }

    private static func target(_ node: AXUIElement, role: ControlTarget.Role, id: Int) -> ControlTarget? {
        guard let bounds = ScreenReader.frame(of: node), !bounds.isEmpty,
            bounds.origin.x.isFinite, bounds.origin.y.isFinite, bounds.width.isFinite, bounds.height.isFinite
        else { return nil }
        let focused = role == .field && value(node, kAXFocusedAttribute) as? Bool == true
        let label =
            ScreenReader.string(node, kAXTitleAttribute) ?? ScreenReader.string(node, kAXDescriptionAttribute)
            ?? (focused ? "Text field" : "")
        guard !label.isEmpty, label.count <= 160, ControlPolicy.printable(label) else { return nil }
        let enabled = value(node, kAXEnabledAttribute) as? Bool ?? true
        if role != .field {
            var actions: CFArray?
            guard AXUIElementCopyActionNames(node, &actions) == .success,
                (actions as? [String])?.contains(kAXPressAction) == true
            else { return nil }
        }
        return ControlTarget(
            id: id, name: label, role: role, frame: bounds, enabled: enabled,
            checked: role == .checkbox ? checked(node) : nil, focused: focused,
            selection: focused ? selection(node) : nil)
    }

    private enum ReadFailure: Error { case interrupted }

    /// WebKit can replace an AX subtree during a read. Discard the whole
    /// partial observation and start at the same window once, inside the
    /// same deadline. Never retry a press, keystroke or insertion.
    static func scan(window: AXUIElement) throws -> Self {
        let deadline = ContinuousClock.now + .milliseconds(850)
        for _ in 0..<2 {
            try Task.checkCancellation()
            do {
                return try collect(window: window, deadline: deadline)
            } catch ReadFailure.interrupted {
                if ContinuousClock.now >= deadline { break }
            }
        }
        throw ControlIssue.incomplete
    }

    /// Only read interactive labels and checkbox state. Never the contents of a
    /// document, a text field or the clipboard. No truncated tree authorizes a click.
    private static func collect(window: AXUIElement, deadline: ContinuousClock.Instant) throws -> Self {
        AXUIElementSetMessagingTimeout(window, 0.08)
        guard let frame = ScreenReader.frame(of: window), !frame.isEmpty else { throw ControlIssue.unavailable }
        let title = ScreenReader.string(window, kAXTitleAttribute) ?? ""
        var queue = [(window, 0)]
        var targets: [ControlTarget] = []
        var handles: [AXUIElement] = []
        var protected = false
        while let (element, depth) = queue.popLast() {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline, depth < 40, targets.count < 500, queue.count < 2500 else {
                throw ControlIssue.incomplete
            }
            AXUIElementSetMessagingTimeout(element, 0.08)
            guard let role = ScreenReader.string(element, kAXRoleAttribute) else { throw ReadFailure.interrupted }
            if role == "AXSecureTextField" || (ControlTarget.Role(accessibility: role) == .field && secure(element)) {
                protected = true
                if value(element, kAXFocusedAttribute) as? Bool == true { throw ControlIssue.privateWindow }
                continue
            }
            if let kind = ControlTarget.Role(accessibility: role),
                let item = target(element, role: kind, id: targets.count + 1),
                frame.intersects(item.frame)
            {
                targets.append(item)
                handles.append(element)
            }
            // Skip leaf nodes, notably editor content and static prose.
            if role == kAXStaticTextRole || role == kAXTextAreaRole || role == kAXTextFieldRole { continue }
            var result: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &result)
            if status == .noValue || status == .attributeUnsupported { continue }
            if status == .cannotComplete || status == .invalidUIElement { throw ReadFailure.interrupted }
            guard status == .success, let children = result as? [AXUIElement], children.count < 2500 else {
                throw ControlIssue.incomplete
            }
            queue.append(contentsOf: children.reversed().map { ($0, depth + 1) })
        }
        return Self(
            window: window, title: title, frame: frame, targets: targets, handles: handles,
            containsProtectedField: protected)
    }

    func element(for item: ControlTarget) -> AXUIElement? {
        guard let index = targets.firstIndex(of: item) else { return nil }
        return handles[index]
    }

    /// Check the actual handle again. Matching titles alone cannot detect a replaced control.
    func stillMatches(_ item: ControlTarget) -> Bool {
        guard let element = element(for: item), Self.role(of: element) == item.role, !Self.secure(element),
            Self.target(element, role: item.role, id: item.id) == item,
            let owner = ScreenReader.element(element, kAXWindowAttribute)
        else { return false }
        return CFEqual(window, owner)
    }
}
