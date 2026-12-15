import CoreGraphics
import Foundation

/// A description of one control for the current observation. No saved AX references,
/// text-field contents or arbitrary coordinates can come back from a planner.
public struct ControlTarget: Sendable, Equatable, Identifiable {
    public enum Role: String, Sendable, Codable {
        case button, checkbox, link, tab, field, menu, item, canvas
    }

    public let id: Int
    /// Keep the real label for identity checks, even if it equals the display fallback.
    let label: String
    public var name: String { label.isEmpty && role == .field ? "Text field" : label }
    public let role: Role
    public let frame: CGRect
    public let enabled: Bool
    public let checked: Bool?
    public let focused: Bool
    /// The insertion point or replacement range. Kept on the Mac. Neither
    /// the selected text nor the range belongs in the planner payload.
    public let selection: NSRange?

    public init(
        id: Int, name: String, role: Role, frame: CGRect = .zero, enabled: Bool = true,
        checked: Bool? = nil, focused: Bool = false, selection: NSRange? = nil
    ) {
        self.id = id
        label = name
        self.role = role
        self.frame = frame
        self.enabled = enabled
        self.checked = checked
        self.focused = focused
        self.selection = selection
    }

    func matches(_ query: String) -> Bool {
        let title = ControlCommand.normalize(name)
        let words = ControlCommand.normalize(query)
        return !title.isEmpty && (words == title || words == title + " " + role.rawValue)
    }
}

public enum ControlDirection: String, Sendable, CaseIterable {
    case up, down, left, right
}

/// Shortcuts have fixed meanings and no arbitrary key sequences.
public enum ControlKey: String, Sendable, CaseIterable {
    case nextTab = "next tab"
    case previousTab = "previous tab"
    case newTab = "new tab"
    case newWindow = "new window"
    case find, undo, redo, back, forward
    case zoomIn = "zoom in"
    case zoomOut = "zoom out"
    case selectAll = "select all"
    case tab
    case arrowUp = "up arrow", arrowDown = "down arrow", arrowLeft = "left arrow", arrowRight = "right arrow"
    case pageUp = "page up", pageDown = "page down"
}

public enum ControlStep: Sendable, Equatable {
    case gesture(ControlGesture, ControlTarget, ControlTarget?)
    case menu([String])
    case window(ControlWindow)
    case press(ControlTarget)
    case set(ControlTarget, Bool)
    case type(ControlTarget, String)
    case focus(ControlTarget)
    case show(ControlTarget)
    case scroll(ControlDirection)
    case key(ControlKey)
    case open(String)

    public var target: ControlTarget? {
        switch self {
        case .press(let item), .set(let item, _), .type(let item, _), .focus(let item), .show(let item): item
        case .gesture(_, let source, _): source
        case .open, .scroll, .key, .menu, .window: nil
        }
    }

    public var title: String {
        switch self {
        case .gesture(let action, let item, let end): action.title(item.name, to: end?.name)
        case .window(let position): position.title
        case .menu(let labels): "Choose " + labels.joined(separator: " › ")
        case .press(let item): "Click \(item.name)"
        case .set(let item, let value): "Turn \(value ? "on" : "off") \(item.name)"
        case .type(let item, let text):
            (item.selection?.length ?? 0) > 0 ? "Replace selection with “\(text)”" : "Type “\(text)”"
        case .focus(let item): "Focus \(item.name)"
        case .show(let item): item.name
        case .scroll(let direction): "Scroll \(direction.rawValue)"
        case .key(let key): key.rawValue.prefix(1).uppercased() + key.rawValue.dropFirst()
        case .open(let name): "Open \(name)"
        }
    }
}

public enum ControlResolution: Sendable, Equatable {
    case missing, ambiguous, disabled
    case already(String)
    case ready(ControlStep)
}

public enum ControlCommand: Sendable, Equatable {
    case gesture(ControlGesture, String, String?)
    case menu([String])
    case window(ControlWindow)
    case browse
    case press(String)
    case set(String, Bool)
    case type(String)
    case show(String)
    case showSetting(String, Bool)
    case focus(String)
    case scroll(ControlDirection)
    case key(ControlKey)
    case open(String)

    static func normalize(_ source: String) -> String {
        source.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public func resolve(in items: [ControlTarget], applications: [String] = []) -> ControlResolution {
        switch self {
        case .gesture(let kind, let name, let end):
            return Self.resolveGesture(kind, name: name, end: end, in: items)
        case .window(let placement): return .ready(.window(placement))
        case .menu(let path): return .ready(.menu(path))
        case .browse: return items.isEmpty ? .missing : .ambiguous
        case .open(let app):
            let name = Self.normalize(app)
            let aliases = ["settings": "system settings", "files": "finder", "chrome": "google chrome"]
            let matches = applications.filter { Self.normalize($0) == (aliases[name] ?? name) }
            guard let title = matches.first else { return .missing }
            return matches.count == 1 ? .ready(.open(title)) : .ambiguous
        case .scroll(let direction): return .ready(.scroll(direction))
        case .key(let key): return .ready(.key(key))
        case .type(let text):
            return Self.single(items.filter { $0.role == .field && $0.focused }) {
                .ready(.type($0, text))
            }
        case .focus(let query), .press(let query), .show(let query), .showSetting(let query, _), .set(let query, _):
            return Self.single(items.filter { $0.matches(query) }) { target in
                switch self {
                case .show: return .ready(.show(target))
                case .showSetting: return target.checked != nil ? .ready(.show(target)) : .missing
                case .focus: return target.role == .field ? .ready(.focus(target)) : .missing
                case .set(_, let desired):
                    guard target.role == .checkbox, let checked = target.checked else { return .missing }
                    if checked == desired { return .already("Already \(desired ? "on" : "off") · \(target.name)") }
                    return .ready(.set(target, desired))
                case .press:
                    if target.role == .field { return .ready(.focus(target)) }
                    if let checked = target.checked { return .ready(.set(target, !checked)) }
                    return .ready(.press(target))
                default: return .missing
                }
            }
        }
    }

    static func single(
        _ matches: [ControlTarget], step: (ControlTarget) -> ControlResolution
    ) -> ControlResolution {
        guard let target = matches.first else { return .missing }
        guard matches.count == 1 else { return .ambiguous }
        guard target.enabled else { return .disabled }
        return step(target)
    }

    /// One explicit command at a time. Everything after "type" is literal, even a command separator.
    public static func parse(_ text: String) -> [Self]? {
        guard text.utf8.count <= 4000 else { return nil }
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var steps: [Self] = []
        while !rest.isEmpty && steps.count < 8 {
            for prefix in ["could you ", "can you ", "would you "] {
                if let body = removing(prefix, from: rest) {
                    rest = body
                    if rest.last == "?" { rest.removeLast() }
                    break
                }
            }
            rest = removing("please ", from: rest) ?? rest
            if let body = removing("type ", from: rest) ?? removing("insert ", from: rest) {
                guard !body.isEmpty, ControlPolicy.printable(body) else { return nil }
                return steps + [.type(body)]
            }
            let separator = rest.range(
                of:
                    #"(?i),?\s+(?:(?:and\s+)?then|and(?=\s+(?:turn on|turn off|click|focus|scroll|check off|type)\s))\s+"#,
                options: .regularExpression)
            var phrase = String(rest[..<(separator?.lowerBound ?? rest.endIndex)])
            if phrase.last == "." { phrase.removeLast() }
            if let list = removing("check off ", from: phrase) {
                let names = list.components(separatedBy: " and ").map { $0.trimmingCharacters(in: .whitespaces) }
                guard names.count + steps.count <= 8,
                    names.allSatisfy({ !$0.isEmpty && $0.count <= 160 && ControlPolicy.printable($0) })
                else { return nil }
                steps += names.map { .set($0, true) }
            } else {
                guard let command = singleCommand(phrase) else { return nil }
                steps.append(command)
            }
            rest = separator.map { String(rest[$0.upperBound...]) } ?? ""
        }
        return !steps.isEmpty && rest.isEmpty ? steps : nil
    }

    private static func singleCommand(_ text: String) -> Self? {
        let normalized = normalize(text)
        for direction in ControlDirection.allCases {
            let scroll = "scroll \(direction.rawValue)"
            if normalized == scroll || normalized == scroll + " a page" { return .scroll(direction) }
        }
        if let key = ControlKey(rawValue: normalized) { return .key(key) }
        switch normalized {
        case "show controls", "show me controls", "show numbers", "number the controls": return .browse
        case "go back": return .key(.back)
        case "go forward": return .key(.forward)
        case "press tab": return .key(.tab)
        case "open a new tab", "open new tab", "create a new tab": return .key(.newTab)
        case "open a new window", "open new window": return .key(.newWindow)
        case "go to the next tab", "switch to the next tab": return .key(.nextTab)
        case "go to the previous tab", "switch to the previous tab": return .key(.previousTab)
        case "make the text bigger", "make the text larger": return .key(.zoomIn)
        case "make the text smaller": return .key(.zoomOut)
        default: break
        }
        guard text.count <= 160, ControlPolicy.printable(text) else { return nil }
        if let extra = additional(text) { return extra }
        if text.contains(">") || normalized.hasPrefix("press command ") || normalized.hasPrefix("press control ") {
            return nil
        }
        if let rest = removing("show me where to ", from: text) {
            for prefix in ["turn on ", "turn off ", "enable ", "disable "] {
                if let setting = removing(prefix, from: rest), !setting.isEmpty {
                    return .showSetting(
                        removing("the ", from: setting) ?? setting, prefix == "turn on " || prefix == "enable ")
                }
            }
            if let button = removing("click ", from: rest) { return .show(removing("the ", from: button) ?? button) }
            // A speech engine may join "on" or "off" to the following word.
            // Only recover it in a pointing request, against an exact checkbox label.
            for prefix in ["turn on", "turn off"] {
                if let name = removing(prefix, from: rest), !name.isEmpty {
                    return .showSetting(name, prefix == "turn on")
                }
            }
            return nil
        }
        if let setting = removing("turn ", from: text) {
            for suffix in [" on", " off"] where setting.lowercased().hasSuffix(suffix) {
                let name = String(setting.dropLast(suffix.count))
                return .set(removing("the ", from: name) ?? name, suffix == " on")
            }
        }
        for verb in ["open ", "launch ", "switch to "] {
            if let name = removing(verb, from: text), !name.isEmpty, !name.contains("/"), !name.contains(":") {
                return .open(name)
            }
        }
        for prefix in [
            "turn on ", "turn off ", "enable ", "disable ", "check ", "uncheck ",
            "show me ", "highlight ", "point to ", "focus ", "click on ", "click ", "press ", "select ",
        ] {
            guard let rest = removing(prefix, from: text) else { continue }
            let name = removing("the ", from: rest) ?? rest
            guard !name.isEmpty else { return nil }
            switch prefix {
            case "turn on ", "enable ", "check ": return .set(name, true)
            case "turn off ", "disable ", "uncheck ": return .set(name, false)
            case "show me ", "highlight ", "point to ": return .show(name)
            case "focus ": return .focus(name)
            default: return .press(name)
            }
        }
        return nil
    }

    private static func removing(_ prefix: String, from text: String) -> String? {
        guard text.lowercased().hasPrefix(prefix) else { return nil }
        return text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }
}
extension ControlCommand {
    var scope: ControlRead {
        switch self {
        case .open: .application
        case .scroll, .key, .menu, .window: .window
        default: .controls
        }
    }
}

extension ControlStep {
    var scope: ControlRead {
        if needsPicture { return .visual }
        switch self {
        case .open: return .application
        case .scroll, .key, .menu, .window: return .window
        default: return .controls
        }
    }

    var isScroll: Bool {
        if case .scroll = self { return true }
        if case .gesture(.scroll, _, _) = self { return true }
        return false
    }
}
