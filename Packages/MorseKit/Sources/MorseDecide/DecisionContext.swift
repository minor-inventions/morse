import Foundation

/// What a decision is made about. `text`, `images` and `state` go to the model; the facts
/// below them are for the rules and never leave the Mac unless the caller also puts them in
/// `state`.
public struct DecisionContext: Sendable {
    /// What was said, the planned step, the expected effect: whatever the questions refer to.
    public var text: String
    /// Screenshots, newest last.
    public var images: [DecisionImage]
    /// Structured state for the model (the plan, the target's details), sent as JSON.
    public var state: JSONValue?
    /// The control the next action works on, for the risk rules.
    public var target: ControlFacts?
    /// Accessibility state before and after the last action, for the step rules.
    public var before: ScreenFacts?
    public var after: ScreenFacts?
    /// What the last action should have done, for the step rules.
    public var expected: Expectation?

    public init(
        text: String = "", images: [DecisionImage] = [], state: JSONValue? = nil, target: ControlFacts? = nil,
        before: ScreenFacts? = nil, after: ScreenFacts? = nil, expected: Expectation? = nil
    ) {
        self.text = text
        self.images = images
        self.state = state
        self.target = target
        self.before = before
        self.after = after
        self.expected = expected
    }
}

/// An encoded picture: PNG or JPEG bytes.
public struct DecisionImage: Sendable, Hashable {
    public var data: Data
    /// "image/png" or "image/jpeg".
    public var type: String

    public init(data: Data, type: String) {
        self.data = data
        self.type = type
    }

    /// `data:image/png;base64,…`, how both decision APIs take a picture.
    public var dataURL: String { "data:\(type);base64,\(data.base64EncodedString())" }
}

/// The control an action is about to work on, as Accessibility describes it.
public struct ControlFacts: Sendable, Hashable, Codable {
    /// The Accessibility role, like "AXButton" or "AXSecureTextField".
    public var role: String
    /// Its title or description.
    public var label: String
    /// The front window's title.
    public var window: String
    public var app: String

    public init(role: String, label: String, window: String = "", app: String = "") {
        self.role = role
        self.label = label
        self.window = window
        self.app = app
    }
}

/// One element of an Accessibility snapshot.
public struct ScreenElement: Sendable, Hashable, Codable {
    public var role: String
    public var label: String
    public var value: String?

    public init(role: String, label: String, value: String? = nil) {
        self.role = role
        self.label = label
        self.value = value
    }
}

/// What Accessibility showed at one moment: enough to tell whether an action took.
public struct ScreenFacts: Sendable, Hashable, Codable {
    public var app: String
    public var window: String
    public var focused: ScreenElement?
    public var elements: [ScreenElement]

    public init(app: String, window: String, focused: ScreenElement? = nil, elements: [ScreenElement] = []) {
        self.app = app
        self.window = window
        self.focused = focused
        self.elements = elements
    }
}

/// What an action should change, in terms the rules can check against Accessibility.
public enum Expectation: Sendable, Hashable, Codable {
    /// The element labelled this shows this value (a field's text, a checkbox's "1").
    case value(label: String, equals: String)
    /// Focus moves to the element labelled this.
    case focused(label: String)
    /// The front window's title contains this.
    case window(title: String)
    /// This app comes to the front.
    case app(name: String)
    /// An element labelled this shows up.
    case appears(label: String)
    /// The element labelled this goes away.
    case disappears(label: String)
}

/// JSON for `DecisionContext.state`.
public enum JSONValue: Sendable, Hashable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// As `JSONSerialization` takes it.
    var foundation: Any {
        switch self {
        case .null: NSNull()
        case .bool(let value): value
        case .number(let value): value
        case .string(let value): value
        case .array(let value): value.map(\.foundation)
        case .object(let value): value.mapValues(\.foundation)
        }
    }
}
