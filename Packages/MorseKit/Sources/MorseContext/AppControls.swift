import AppKit
import ApplicationServices

/// One control of an app's front window, numbered for a planner to name as `#N`.
public struct AppControl: Sendable, Equatable {
    /// From 1, in reading order of the walk (breadth-first from the window).
    public let number: Int
    /// "button", "text field", "checkbox", …
    public let role: String
    /// Its title, description or placeholder. Nil for a secure field, which is never read.
    public let label: String?
    /// Its title alone, when `label` has more.
    public let title: String?
    /// A field's text, a checkbox's state. Nil for a secure field.
    public let value: String?
    /// Global points.
    public let frame: CGRect
    /// A password field: listed so the planner knows it's there, nothing in it read.
    public let secure: Bool

    public init(
        number: Int, role: String, label: String?, title: String? = nil, value: String?, frame: CGRect,
        secure: Bool = false
    ) {
        self.title = title
        self.number = number
        self.role = role
        self.label = label
        self.value = value
        self.frame = frame
        self.secure = secure
    }
}

/// Reads the controls of an app's focused window through Accessibility, for a computer-use
/// planner: what can be pressed, typed into or focused, each with where it is. One read
/// per planning turn, held in memory. A secure field's label and value are never read, and
/// nothing inside it is visited.
public enum AppControls {
    /// Roles a planner can act on, and what it's told each is.
    static let roles: [String: String] = [
        "AXButton": "button", "AXTextField": "text field", "AXTextArea": "text area", "AXCheckBox": "checkbox",
        "AXRadioButton": "radio button", "AXPopUpButton": "pop-up button", "AXComboBox": "combo box",
        "AXLink": "link", "AXMenuButton": "menu button", "AXMenuItem": "menu item", "AXSlider": "slider",
        "AXIncrementor": "stepper", "AXDisclosureTriangle": "disclosure triangle", "AXSearchField": "search field",
    ]
    static let subroles: [String: String] = [
        "AXSearchField": "search field", "AXTabButton": "tab", "AXSwitch": "switch",
    ]
    /// Whether an Accessibility role is one a user acts on, not text or a group.
    static func isControl(_ role: String) -> Bool { roles[role] != nil }

    /// Longest label or value passed on, in characters.
    static let longest = 80

    /// The Accessibility role behind a plain role name, for rules that read roles: a subrole's
    /// name gives its subrole ("tab" is AXTabButton).
    package static func role(named name: String) -> String {
        (subroles.first { $0.value == name } ?? roles.first { $0.value == name })?.key ?? name
    }

    /// The focused window's controls, up to `limit` or until `deadline` passes, keeping each
    /// control's Accessibility handle in `handles` (if given) for acting on it by number later
    /// in the turn. Empty without Accessibility, for Morse itself, or with no window.
    public static func read(
        pid: Int32, into handles: Handles? = nil, limit: Int = 120, deadline: Duration = .milliseconds(400)
    ) -> [AppControl] {
        guard pid != getpid(), let window = ScreenReader.focusedWindow(pid: pid) else { return [] }
        let ends = ContinuousClock.now.advanced(by: deadline)
        var controls: [AppControl] = []
        var queue = [window]
        var visited = 0
        // An app that stops answering part-way leaves controls out without saying so.
        var whole = true
        while !queue.isEmpty, controls.count < limit, ContinuousClock.now < ends, visited < 4000 {
            guard !Task.isCancelled else { return [] }
            let element = queue.removeFirst()
            visited += 1
            // Check before reading any content. Never visit a secure field's children.
            guard let (role, secure) = ScreenReader.kind(of: element) else {
                whole = false
                continue
            }
            if secure {
                if let frame = ScreenReader.frame(of: element), frame.width > 0, frame.height > 0 {
                    handles?.keep(element, as: controls.count + 1, pid: pid)
                    controls.append(
                        AppControl(
                            number: controls.count + 1, role: "secure text field", label: nil, value: nil,
                            frame: frame, secure: true))
                }
                continue
            }
            // Subroles only refine roles in this list, so anything else is never read: most of a
            // window is groups and text.
            if roles[role] == nil {
                if visited > 1 { handles?.keep(other: element) }
            } else if let control = control(element, role: role, number: controls.count + 1) {
                handles?.keep(element, as: control.number, pid: pid)
                controls.append(control)
            } else if ScreenReader.frame(of: element).map({ $0.width > 0 && $0.height > 0 }) != false {
                // One with no size can't be seen; any other was lost to a failed read.
                whole = false
            }
            guard let children = ScreenReader.readChildren(of: element) else {
                whole = false
                continue
            }
            queue += children
        }
        if whole, queue.isEmpty { handles?.finish() }
        return controls
    }

    /// `element`'s label now, as a read would give it: nil for a secure field or none.
    public static func label(of element: AXUIElement) -> String? {
        guard let (role, secure) = ScreenReader.kind(of: element), !secure else { return nil }
        return control(element, role: role, number: 0)?.label
    }

    private static func control(_ element: AXUIElement, role: String, number: Int) -> AppControl? {
        let keys = [
            kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute,
            kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute,
        ]
        guard let attributes = ScreenReader.Attributes(element, keys) else { return nil }
        let subrole = attributes.string(kAXSubroleAttribute)
        guard let name = subrole.flatMap({ subroles[$0] }) ?? roles[role], let frame = attributes.frame,
            frame.width > 0, frame.height > 0
        else { return nil }
        let parts = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute]
            .compactMap { attributes.string($0) }
        var label: [String] = []
        for part in parts where !label.contains(part) { label.append(part) }
        let value = attributes.string(kAXValueAttribute) ?? attributes.number.map(String.init)
        return AppControl(
            number: number, role: name, label: label.isEmpty ? nil : clipped(label.joined(separator: " — ")),
            title: label.count > 1 ? attributes.string(kAXTitleAttribute).map(clipped) : nil, value: value.map(clipped),
            frame: frame)
    }

    static func clipped(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        return line.count <= longest ? line : String(line.prefix(longest - 1)) + "…"
    }
}

extension AppControls {
    /// The Accessibility handles of one read's controls, by number: what acting on `#N` uses,
    /// so it reaches the element the planner was told about, not whatever has that number now.
    /// Held for one turn, in memory only.
    public final class Handles: @unchecked Sendable {
        // @unchecked: every access holds `lock`; AXUIElement handles may be used from any thread.
        private let lock = NSLock()
        private var elements: [Int: AXUIElement] = [:]
        private var owner: Int32?
        private var complete = false
        /// Text, rows and groups: kept unread, for `isNamed`.
        private var others: [AXUIElement] = []

        /// The app whose controls these are.
        public var pid: Int32? { lock.withLock { owner } }

        /// The read reached the end of the window, within its limit and time.
        public var isComplete: Bool { lock.withLock { complete } }

        public init() {}

        func keep(other element: AXUIElement) { lock.withLock { others.append(element) } }

        /// Whether anything in the window besides the controls has a name that `matches`: a sidebar
        /// row "Archive" next to the button. What's inside `control` is the control's own text.
        /// True as well when it can't be told in time.
        public func isNamed(
            outside control: CGRect, within time: Duration = .milliseconds(300), _ matches: (String) -> Bool
        ) -> Bool {
            let ends = ContinuousClock.now.advanced(by: time)
            let names = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
            for element in lock.withLock({ others }) {
                guard ContinuousClock.now < ends,
                    let read = ScreenReader.Attributes(element, names + [kAXPositionAttribute, kAXSizeAttribute])
                else { return true }
                guard names.contains(where: { read.string($0).map(matches) == true }) else { continue }
                if let frame = read.frame, control.insetBy(dx: -1, dy: -1).contains(frame) { continue }
                return true
            }
            return false
        }

        func finish() { lock.withLock { complete = true } }

        /// False when the app says the control can't be used now; nil when it doesn't say.
        public func isEnabled(_ number: Int) -> Bool? {
            guard let element = element(number) else { return nil }
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &value) == .success else {
                return nil
            }
            return (value as? NSNumber)?.boolValue
        }

        func keep(_ element: AXUIElement, as number: Int, pid: Int32) {
            lock.withLock {
                elements[number] = element
                owner = pid
            }
        }

        package func element(_ number: Int) -> AXUIElement? {
            lock.withLock { elements[number] }
        }
    }
}
