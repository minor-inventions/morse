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

    static func checked(_ node: AXUIElement) -> Bool? {
        checked(value(node, kAXValueAttribute) as? Int)
    }

    private static func checked(_ value: Int?) -> Bool? {
        switch value {
        case 0: false
        case 1: true
        default: nil
        }
    }

    static func selection(_ node: AXUIElement) -> NSRange? {
        guard let range = ScreenReader.selectedRange(of: node), range.location < Int.max - 4000 else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    static func isFocused(_ node: AXUIElement, pid: Int32) -> Bool {
        guard role(of: node) == .field, value(node, kAXFocusedAttribute) as? Bool == true,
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
        guard let kind = ScreenReader.kind(of: node), !kind.secure else { return nil }
        return ControlTarget.Role(accessibility: kind.role)
    }

    private static func target(_ node: AXUIElement, role: ControlTarget.Role, id: Int) throws -> ControlTarget? {
        var keys = [
            kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXEnabledAttribute,
        ]
        if role == .field { keys.append(kAXFocusedAttribute) }
        if role == .checkbox { keys.append(kAXValueAttribute) }
        guard let info = ScreenReader.Attributes(node, keys) else { throw ReadFailure.interrupted }
        guard let bounds = info.frame, !bounds.isEmpty,
            bounds.origin.x.isFinite, bounds.origin.y.isFinite, bounds.width.isFinite, bounds.height.isFinite
        else { return nil }
        let focused = info.focused
        let label = info.string(kAXTitleAttribute) ?? info.string(kAXDescriptionAttribute) ?? ""
        guard focused || !label.isEmpty, label.count <= 160, ControlPolicy.printable(label) else { return nil }
        if role != .field {
            var actions: CFArray?
            let status = AXUIElementCopyActionNames(node, &actions)
            if status == .cannotComplete || status == .invalidUIElement { throw ReadFailure.interrupted }
            guard status == .success, (actions as? [String])?.contains(kAXPressAction) == true else { return nil }
        }
        return ControlTarget(
            id: id, name: label, role: role, frame: bounds, enabled: info.enabled ?? true,
            checked: checked(info.number), focused: focused,
            selection: focused ? selection(node) : nil)
    }

    private enum ReadFailure: Error { case interrupted }

    /// WebKit can replace an AX subtree during a read. Discard the whole
    /// partial observation and give slow replies more time on the second
    /// read, within the original deadline. Never repeat an input.
    static func scan(window: AXUIElement) throws -> Self {
        let deadline = ContinuousClock.now + .milliseconds(850)
        for timeout: Float in [0.08, 0.20] {
            try Task.checkCancellation()
            do {
                return try collect(window: window, deadline: deadline, timeout: timeout)
            } catch ReadFailure.interrupted {
                if ContinuousClock.now >= deadline { break }
            }
        }
        throw ControlIssue.incomplete
    }

    /// Only read interactive labels and checkbox state. Never the contents of a
    /// document, a text field or the clipboard. No truncated tree authorizes a click.
    private static func collect(window: AXUIElement, deadline: ContinuousClock.Instant, timeout: Float) throws -> Self {
        AXUIElementSetMessagingTimeout(window, timeout)
        let keys = [kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute]
        guard let info = ScreenReader.Attributes(window, keys) else { throw ReadFailure.interrupted }
        guard let frame = info.frame, !frame.isEmpty else { throw ControlIssue.unavailable }
        let title = info.string(kAXTitleAttribute) ?? ""
        var queue = [(window, 0)]
        var targets: [ControlTarget] = []
        var handles: [AXUIElement] = []
        var protected = false
        while let (element, depth) = queue.popLast() {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline, depth < 40, targets.count < 500, queue.count < 2500 else {
                throw ControlIssue.incomplete
            }
            AXUIElementSetMessagingTimeout(element, timeout)
            guard let (role, secure) = ScreenReader.kind(of: element) else { throw ReadFailure.interrupted }
            if secure {
                protected = true
                if value(element, kAXFocusedAttribute) as? Bool == true { throw ControlIssue.privateWindow }
                continue
            }
            if let kind = ControlTarget.Role(accessibility: role),
                let item = try target(element, role: kind, id: targets.count + 1),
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
        guard ContinuousClock.now < deadline else { throw ControlIssue.incomplete }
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
        guard let element = element(for: item), Self.role(of: element) == item.role,
            (try? Self.target(element, role: item.role, id: item.id)) == item,
            let owner = ScreenReader.element(element, kAXWindowAttribute)
        else { return false }
        return CFEqual(window, owner)
    }
}
