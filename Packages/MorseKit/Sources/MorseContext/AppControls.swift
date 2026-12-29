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
    public package(set) var title: String?
    /// A field's text, a checkbox's state. Nil for a secure field.
    public let value: String?
    /// Global points.
    public let frame: CGRect
    /// A password field: listed so the planner knows it's there, nothing in it read.
    public let secure: Bool
    /// The text next to it, when its label alone doesn't say which it is (`AppControls.telling`).
    public internal(set) var beside: [String] = []

    public init(number: Int, role: String, label: String?, value: String?, frame: CGRect, secure: Bool = false) {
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
    /// Longest label or value passed on, in characters.
    package static let longest = 80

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
        look(pid: pid, into: handles, limit: limit, deadline: deadline).controls
    }

    /// One read of a window.
    public struct Look: Sendable {
        /// Controls that share a name come with the text beside them.
        public var controls: [AppControl]
        /// The window's plain text in view, each piece clipped like a label.
        public var words: [Word]
        /// It stopped at the limit or the deadline, or part of the window didn't answer: what's missing may
        /// well be there.
        public var partial: Bool

        public init(controls: [AppControl] = [], words: [Word] = [], partial: Bool = false) {
            (self.controls, self.words, self.partial) = (controls, words, partial)
        }
    }

    /// `read`, with the window's plain text in view, at most `limit` pieces.
    public static func look(
        pid: Int32, into handles: Handles? = nil, limit: Int = 120, deadline: Duration = .milliseconds(400)
    ) -> Look {
        guard pid != getpid() else { return Look() }
        ScreenReader.wake(pid: pid)
        guard let window = ScreenReader.focusedWindow(pid: pid) else { return Look() }
        let view = ScreenReader.frame(of: window)
        let ends = ContinuousClock.now.advanced(by: deadline)
        var controls: [AppControl] = [], words: [Word] = []
        var queue = [window]
        var visited = 0, missed = false
        while !queue.isEmpty, controls.count < limit, ContinuousClock.now < ends, visited < 4000 {
            guard !Task.isCancelled else { return Look() }
            let element = queue.removeFirst()
            visited += 1
            // Check before reading any content. Never visit a secure field's children.
            guard let (role, secure) = ScreenReader.kind(of: element) else {
                missed = true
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
            if role == kAXStaticTextRole, words.count < limit {
                if let read = ScreenReader.Attributes(element, textKeys) {
                    if let text = text(read, in: view) { words.append(text) }
                } else {
                    missed = true
                }
            }
            // Subroles only refine roles in this list, so nothing is read of the groups most of a
            // window is.
            if roles[role] != nil {
                guard let read = ScreenReader.Attributes(element, controlKeys), matches(read, role: role) else {
                    missed = true
                    continue
                }
                if let control = control(read, role: role, number: controls.count + 1) {
                    handles?.keep(element, as: control.number, pid: pid)
                    controls.append(control)
                } else if read.frame == nil {
                    missed = true
                }
            }
            if let children = ScreenReader.childrenRead(of: element) { queue += children } else { missed = true }
        }
        return Look(
            controls: telling(controls, by: words), words: words,
            partial: missed || !queue.isEmpty || words.count >= limit)
    }

    /// `element`'s label now, as a read would give it: nil for a secure field or none.
    public static func label(of element: AXUIElement) -> String? {
        guard let (role, secure) = ScreenReader.kind(of: element), !secure,
            let read = ScreenReader.Attributes(element, labelKeys), matches(read, role: role)
        else { return nil }
        return control(read, role: role, number: 0)?.label
    }

    private static let textKeys = [kAXValueAttribute, kAXPositionAttribute, kAXSizeAttribute]
    // The app can change the field between the initial check and the content read.
    static func matches(_ attributes: ScreenReader.Attributes, role: String) -> Bool {
        guard let kind = ScreenReader.kind(in: attributes) else { return false }
        return !kind.secure && kind.role == role
    }

    private static let controlKeys = labelKeys + [kAXValueAttribute]
    static let labelKeys = [
        kAXRoleAttribute,
        kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute,
        kAXPositionAttribute, kAXSizeAttribute,
    ]

    private static func text(_ attributes: ScreenReader.Attributes, in view: CGRect?) -> Word? {
        guard let text = attributes.string(kAXValueAttribute), let frame = attributes.frame,
            view.map(frame.intersects) ?? true
        else { return nil }
        return Word(clipped(text), frame: frame)
    }

    private static func control(_ attributes: ScreenReader.Attributes, role: String, number: Int) -> AppControl? {
        let subrole = attributes.string(kAXSubroleAttribute)
        guard let name = subrole.flatMap({ subroles[$0] }) ?? roles[role], let frame = attributes.frame,
            frame.width > 0, frame.height > 0
        else { return nil }
        let parts = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute]
            .compactMap { attributes.string($0) }
        var label: [String] = []
        for part in parts where !label.contains(part) { label.append(part) }
        let value = attributes.string(kAXValueAttribute) ?? attributes.number.map(String.init)
        var control = AppControl(
            number: number, role: name, label: label.isEmpty ? nil : clipped(label.joined(separator: " — ")),
            value: value.map(clipped), frame: frame)
        if label.count > 1 { control.title = attributes.string(kAXTitleAttribute).map(clipped) }
        return control
    }

    package static func clipped(_ text: String) -> String {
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

        /// The app whose controls these are.
        public var pid: Int32? { lock.withLock { owner } }

        private let enabled: @Sendable (AXUIElement) -> Bool?
        public init() { enabled = { ScreenReader.isEnabled($0) } }
        init(enabled: @escaping @Sendable (AXUIElement) -> Bool?) { self.enabled = enabled }

        func keep(_ element: AXUIElement, as number: Int, pid: Int32) {
            lock.withLock {
                elements[number] = element
                owner = pid
            }
        }

        /// False when the app says the control can't be used now; nil when it doesn't say.
        package func isEnabled(_ number: Int) -> Bool? {
            element(number).flatMap(enabled)
        }

        package func element(_ number: Int) -> AXUIElement? {
            lock.withLock { elements[number] }
        }
    }
}
