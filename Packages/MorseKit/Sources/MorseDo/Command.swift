import Foundation

/// One line the planner wrote, read: what the agent would do on the Mac. Points are in the
/// frame's pixels, as the planner saw it; `FrameGeometry` maps them to screen points.
public enum AgentCommand: Sendable, Equatable {
    case move(PixelPoint)
    case click(PixelPoint, button: MouseButton, count: Int)
    case double(PixelPoint)
    case drag(from: PixelPoint, to: PixelPoint)
    /// Wheel lines; positive `dy` scrolls down, positive `dx` right.
    case scroll(at: PixelPoint, dx: Int, dy: Int)
    case type(String)
    case press(KeyChord)
    /// Press control #N: a button, link, checkbox or menu item, by Accessibility.
    case pressControl(Int)
    /// Put text into text field #N.
    case typeInto(Int, String)
    case focus(Int)
    /// Pick an option, by name, from the menu of pop-up button #N.
    case choose(Int, String)
    case open(OpenTarget)
    /// Milliseconds, at most `AgentCommand.longestWait`.
    case wait(Int)
    case say(String)
    /// Guide mode: a mark on screen showing the user where, with no input posted.
    case show(GuideMark)
    /// A question only the user can answer, with the choices to offer as buttons (none for an
    /// open question). Like `done`, it ends the run: the answer comes as the next request.
    case ask(String, choices: [String])
    case done(String?)
    /// The Mac's calendars, through EventKit rather than the screen.
    case calendar(CalendarStep)
    /// The Mac's sound: no key reaches it from the background.
    case volume(VolumeStep)

    /// The longest `wait` a line may ask for.
    public static let longestWait = 10_000
    /// The most choices `ask` may offer.
    public static let mostChoices = 4
    /// The longest choice, in characters: it shows whole on its button.
    public static let longestChoice = 60

    /// Whether it acts on what's on screen: a point, a control or keys. Planned from one
    /// picture, it means nothing once the screen has changed.
    public var acts: Bool {
        switch self {
        case .move, .click, .double, .drag, .scroll, .type, .press, .pressControl, .typeInto, .focus, .choose: true
        case .open, .wait, .say, .show, .ask, .done, .calendar, .volume: false
        }
    }

    /// Whether it changes something, on screen or not: a second one would change it again.
    var does: Bool {
        switch self {
        case .calendar(.add), .calendar(.move), .volume, .open(.gmail(.draft)), .open(.mail): true
        case .open(.web(let url)): GmailLink.drafts(url)
        default: acts
        }
    }

    /// What a press or click lands on, or the shortcut pressed, to tell when a reply does the same one twice.
    enum Pressed: Hashable {
        case control(Int), point(Int, Int), shortcut(String)
    }

    var pressed: Pressed? {
        switch self {
        case .pressControl(let number), .choose(let number, _): .control(number)
        case .click(let point, _, _), .double(let point):
            // A model can write any number; one past every picture is no point at all.
            if let x = Int(exactly: point.x.rounded()), let y = Int(exactly: point.y.rounded()) {
                .point(x, y)
            } else {
                nil
            }
        case .press(let chord) where SafetyGate.makes(chord): .shortcut(chord.written)
        default: nil
        }
    }

    /// Whether it's placed by what's on screen: it acts, or it marks a spot. Either is held
    /// back once the screen may have changed since the picture.
    public var looks: Bool {
        if case .show = self { return true }
        return acts
    }

    /// The command's first word, for timings: never its text or coordinates.
    public var verb: String {
        switch self {
        case .move: "move"
        case .click: "click"
        case .double: "double"
        case .drag: "drag"
        case .scroll: "scroll"
        case .type, .typeInto: "type"
        case .press, .pressControl: "press"
        case .focus: "focus"
        case .choose: "choose"
        case .open(.gmail): "gmail"
        case .open: "open"
        case .wait: "wait"
        case .say: "say"
        case .show: "show"
        case .ask: "ask"
        case .done: "done"
        case .calendar: "calendar"
        case .volume: "volume"
        }
    }
}

/// A point in the frame's pixels, origin top left.
public struct PixelPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

public enum MouseButton: String, Sendable, CaseIterable {
    case left, right, middle
}

/// A key with the modifiers held while it's pressed: `cmd+shift+t`.
public struct KeyChord: Sendable, Equatable {
    public enum Modifier: String, Sendable, CaseIterable, Comparable {
        case command, control, option, shift, function

        public static func < (a: Self, b: Self) -> Bool {
            allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
        }
    }

    public var modifiers: [Modifier]
    /// A name from `Keys.codes`: "t", "return", "f5".
    public var key: String

    public init(_ modifiers: [Modifier] = [], _ key: String) {
        self.modifiers = Array(Set(modifiers)).sorted()
        self.key = key
    }

    /// `cmd+shift+t`, as the planner writes it.
    public var written: String { parts.joined(separator: "+") }

    /// `["cmd", "shift", "t"]`: modifiers first, as the planner and Cua Driver name them.
    public var parts: [String] {
        let names: [Modifier: String] = [
            .command: "cmd", .control: "ctrl", .option: "option", .shift: "shift", .function: "fn",
        ]
        return modifiers.compactMap { names[$0] } + [key]
    }
}

/// What `open` names.
public enum OpenTarget: Sendable, Equatable {
    /// An app by name: "Safari". Never a file or a folder: the live `open` refuses paths.
    case app(String)
    /// A web page: written in full, or a bare domain given `https://`.
    case web(URL)
    /// A mail draft: `mailto:` with at most `subject` and `body`.
    case mail(URL)
    /// Gmail in the browser, by an address Morse builds: a search or a new draft.
    case gmail(GmailLink)
}

/// A `calendar` line. Days and times stay as written until the step runs, read then by
/// `CalendarDates` against the Mac's clock; `parse` only checks they can be read.
public enum CalendarStep: Sendable, Equatable {
    /// Events from the first day to the last: `calendar find tomorrow`, `calendar find
    /// 2026-12-24 2026-12-26 where`. Locations and notes only when asked for.
    case find(String, details: CalendarDetails = [])
    /// A new event with no invitees: `calendar add "Design review" "thursday 15:00" 1h`. With no
    /// length, an hour, or all day when the start names only a day.
    case add(title: String, start: String, length: String?)
    /// A listed event moved: `calendar move E2 "friday 15:00" [1h]`. One with invitees waits on
    /// the countdown, since they're told.
    case move(event: Int, start: String, length: String?)
    /// A listed event opened in Calendar, for what Morse leaves to the user: deleting, inviting.
    case show(event: Int)
}

/// What a `calendar find` reads besides each event's title, time and calendar.
public struct CalendarDetails: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let location = CalendarDetails(rawValue: 1)
    public static let notes = CalendarDetails(rawValue: 2)
}
