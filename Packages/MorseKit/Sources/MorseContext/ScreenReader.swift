import AppKit
import ApplicationServices
import MorseCore

/// Reads the front window through Accessibility, which Morse already holds for pasting:
/// no new permission.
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

    public struct Window: @unchecked Sendable {
        // @unchecked: private immutable AX handle used only with CFEqual. Every lookup makes its own handle.
        public let pid: Int32
        private let element: AXUIElement

        fileprivate init(pid: Int32, element: AXUIElement) {
            self.pid = pid
            self.element = element
        }

        fileprivate func matches(_ candidate: AXUIElement) -> Bool { CFEqual(element, candidate) }

        @MainActor private var currentElement: AXUIElement? {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                let current = ScreenReader.focusedWindow(pid: pid), matches(current)
            else { return nil }
            return current
        }

        @MainActor public var isCurrent: Bool { currentElement != nil }

        @MainActor public func isCurrent(at frame: CGRect) -> Bool {
            guard let current = currentElement else { return false }
            return ScreenReader.frame(of: current) == frame
        }

        /// A menu or floating panel may cover the rectangle without changing focus.
        /// Ask for the window owning the topmost element at the actual event.
        @MainActor public func owns(_ point: CGPoint) -> Bool {
            guard let current = currentElement, ScreenReader.frame(of: current)?.contains(point) == true else {
                return false
            }
            let desktop = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(desktop, 0.05)
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(desktop, Float(point.x), Float(point.y), &hit) == .success,
                let hit
            else { return false }
            if matches(hit) { return true }
            guard let owner = ScreenReader.element(hit, kAXWindowAttribute) else { return false }
            return matches(owner)
        }
    }

    public static func currentWindow(_ front: FrontApp?) -> Window? {
        guard let pid = front?.pid, let element = focusedWindow(pid: pid) else { return nil }
        return Window(pid: pid, element: element)
    }

    public struct Observation: Sendable {
        public var screen: Screen
        public let window: Window
        /// A selection can displace the last real label in the provider copy.
        /// Step checks compare the unmodified Accessibility observations.
        public let observedElements: [Screen.Element]
    }

    /// Walk the front window breadth-first up to the time, element and character limits.
    /// Run off the main thread. Without Accessibility or a matching window this returns nil.
    /// Bind the screen to the actual AX handle we walked. Looking up the window
    /// again when speech ends could silently bind a guide to a different document.
    public static func observe(
        _ front: FrontApp, deadline limit: Duration = Screen.Limits.walk, includeSelection: Bool = false,
        matching expected: Window? = nil
    ) -> Observation? {
        // Morse's own review can contain source, diagnostics and unsent notes.
        guard let pid = front.pid, pid != getpid(), AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        guard let window = element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute) else {
            return nil
        }
        if let expected, expected.pid != pid || !expected.matches(window) { return nil }
        let ends = ContinuousClock.now.advanced(by: limit)
        var screen = Screen(app: front.name, title: string(window, kAXTitleAttribute), window: frame(of: window))
        if includeSelection, ContinuousClock.now < ends { screen.selection = selection(in: app, window: window) }
        var queue = [window]
        var characters = 0
        while !queue.isEmpty {
            guard !Task.isCancelled else { return nil }
            guard ContinuousClock.now < ends, screen.elements.count < Screen.Limits.elements,
                characters < Screen.Limits.characters
            else {
                screen.cut = true
                break
            }
            let element = queue.removeFirst()
            // Check before reading any content. Never visit a secure field's children.
            guard let (role, secure) = kind(of: element) else {
                screen.cut = true
                continue
            }
            if let label = secure ? Screen.Element.passwordLabel : label(of: element, role: role) {
                screen.elements.append(
                    Screen.Element(
                        id: screen.elements.count + 1, role: String(role.dropFirst(2)), label: label,
                        frame: frame(of: element) ?? .zero))
                characters += label.count
            }
            if !secure { queue += children(of: element) }
        }
        let limited = screen.limited()
        return Observation(
            screen: limited, window: Window(pid: pid, element: window), observedElements: limited.elements)
    }

    /// The label of a non-secure element, or nil for one that only holds others.
    private static func label(of element: AXUIElement, role: String) -> String? {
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

    /// Where the front window of the app with `pid` is now, for marks to follow it.
    /// One Accessibility read; nil when there's no window or no Accessibility.
    public static func windowFrame(pid: Int32) -> CGRect? {
        focusedWindow(pid: pid).flatMap { frame(of: $0) }
    }

    /// The title of the front window of the app with `pid`, or nil.
    public static func windowTitle(pid: Int32) -> String? {
        focusedWindow(pid: pid).flatMap { string($0, kAXTitleAttribute) }
    }

    /// Opaque identity only, to bind a user-requested check to the same focused window.
    package static func focusedWindow(pid: Int32) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        return element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)
    }

    /// Some apps mark a password in the role, others in the subrole. Ask for
    /// both in one round trip, including on the dictation shortcut path.
    package static func kind(of element: AXUIElement) -> (role: String, secure: Bool)? {
        guard let values = Attributes(element, [kAXRoleAttribute, kAXSubroleAttribute]) else { return nil }
        let role = values.string(kAXRoleAttribute)
        let secure =
            role == kAXSecureTextFieldSubrole || values.string(kAXSubroleAttribute) == kAXSecureTextFieldSubrole
        guard let role else { return secure ? (kAXSecureTextFieldSubrole, true) : nil }
        return (role, secure)
    }

    /// Read related attributes in one call. An unsupported attribute may be
    /// absent, but an interrupted read invalidates the entire observation.
    package struct Attributes {
        private let values: [String: AnyObject]

        package init?(_ node: AXUIElement, _ keys: [String]) {
            var result: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node, keys as CFArray, [], &result) == .success,
                let items = result as? [AnyObject], items.count == keys.count
            else { return nil }
            var found: [String: AnyObject] = [:]
            for (key, item) in zip(keys, items) {
                if CFGetTypeID(item) == AXValueGetTypeID(), AXValueGetType(item as! AXValue) == .axError {
                    // AppKit can return .failure for an unnamed text view's description.
                    var error = AXError.success
                    guard AXValueGetValue(item as! AXValue, .axError, &error),
                        error == .attributeUnsupported || error == .noValue
                            || (error == .failure && key == kAXDescriptionAttribute)
                    else { return nil }
                } else {
                    found[key] = item
                }
            }
            values = found
        }

        package var focused: Bool { values[kAXFocusedAttribute] as? Bool == true }
        package var enabled: Bool? { values[kAXEnabledAttribute] as? Bool }
        package var number: Int? { values[kAXValueAttribute] as? Int }

        package func string(_ key: String) -> String? {
            ScreenReader.text(values[key])
        }

        package var frame: CGRect? {
            guard let position = values[kAXPositionAttribute], let size = values[kAXSizeAttribute],
                CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
            else { return nil }
            var point = CGPoint.zero
            var extent = CGSize.zero
            guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
                AXValueGetValue(size as! AXValue, .cgSize, &extent)
            else { return nil }
            return CGRect(origin: point, size: extent)
        }
    }

    static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
            let children = value as? [AXUIElement]
        else { return [] }
        return children
    }

    package static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success, let value,
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)  // Checked by type ID above.
    }

    package static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return text(value)
    }

    private static func text(_ value: AnyObject?) -> String? {
        let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }

    package static func frame(of element: AXUIElement) -> CGRect? {
        Attributes(element, [kAXPositionAttribute, kAXSizeAttribute])?.frame
    }
}
