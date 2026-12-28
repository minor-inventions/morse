import Foundation
import MorseContext

/// What the agent saw before one planning turn: the newest frame of the whole display and
/// the target app's controls. In memory for the turn only; never logged. Not called
/// `Observation`: that would hide the module `@Observable` expands to.
public struct Sight: Sendable {
    /// The app the agent works in, by name.
    public var app: String?
    /// Its process, where Background mode sends keys and typing.
    public var pid: Int32?
    /// The title of its window, for the safety gate.
    public var window: String?
    /// Its window's frame in global points, where guide marks follow it.
    public var windowFrame: CGRect?
    /// The app in front, when it isn't `app`.
    public var front: String?
    /// The display's picture, or nil when Morse may not capture it.
    public var picture: Picture?
    /// Optional local evidence for the planner benchmark's early read. Never sent.
    package var lookFocus: ScreenReader.Focus?
    var browser: BrowserShortcut.Target?
    /// Only for local settling. Never used to target input or sent to the planner.
    var settleWindow: CuaWindowRef?
    /// Unique window at the focused frame, including background targets. Local resume check only.
    var resumeWindow: CuaWindowRef?
    /// What the browser said about loading at this look, so only a load Morse's steps start is
    /// waited for. Only for local settling; never sent to the planner.
    var page: PageLoad.Signs?
    /// The page Morse's steps started loading still hadn't finished after `PageLoad.longest`.
    public var stillLoading = false
    var menuCommand: MenuCommand?
    public var controls: [AppControl]
    /// The window's own text, in view: compared between looks and to tell controls apart, never sent whole.
    public var words: [AppControls.Word]
    /// The window held more than was read.
    public var partial: Bool
    /// Why something is missing, for the person running it: "no Screen Recording".
    public var gaps: [String]
    /// The controls' Accessibility handles, for acting on `#N`. Nil without controls.
    public var handles: AppControls.Handles?

    /// A JPEG of the display and how its pixels map to the screen: one, so they never disagree.
    public struct Picture: Sendable, Equatable {
        public var jpeg: Data
        public var geometry: FrameGeometry

        public init(jpeg: Data, geometry: FrameGeometry) {
            self.jpeg = jpeg
            self.geometry = geometry
        }
    }

    public init(
        app: String?, pid: Int32? = nil, window: String? = nil, windowFrame: CGRect? = nil, front: String? = nil,
        picture: Picture? = nil, controls: [AppControl] = [], words: [AppControls.Word] = [], partial: Bool = false,
        gaps: [String] = [], handles: AppControls.Handles? = nil
    ) {
        self.windowFrame = windowFrame
        self.app = app
        self.pid = pid
        self.window = window
        self.handles = handles
        self.front = front
        self.picture = picture
        self.controls = controls
        self.words = words
        self.partial = partial
        self.gaps = gaps
    }

    public var frame: Data? { picture?.jpeg }
    public var geometry: FrameGeometry? { picture?.geometry }

    public func control(_ number: Int) -> AppControl? {
        controls.first { $0.number == number }
    }
}

/// Looks at the screen before each planning turn.
public protocol Observer: Sendable {
    func observe() async throws -> Sight
    /// Only the front browser and its focus, without reading the page.
    func observeBrowser() async throws -> Sight
    /// A local control request must never fall back to display capture.
    func observeControls() async throws -> Sight
    /// After an `open` ran: later looks are at the app it opened in, in front or not.
    func follow(_ target: OpenTarget) async
    /// After steps ran on what `seen` showed: waits for the screen to settle before the next look.
    func settle(after seen: Sight) async
    /// For `wait`: true once the screen differs from what `seen` showed and has held still,
    /// within `cap`. False when it can't tell: the wait's own pause runs out then.
    func changed(after seen: Sight, within cap: Duration) async -> Bool
    /// After the settle, when steps on what `seen` showed started a page load: waits for it to
    /// finish, at most `PageLoad.longest`. Nil when no load started, or it can't tell.
    func waitForPage(after seen: Sight) async -> PageLoad.Waited?
    /// Throws `AgentError.privateScreen` when a password shows now. Reads nothing else.
    func check() async throws
}

extension Observer {
    public func observeBrowser() async throws -> Sight { Sight(app: nil) }
    public func observeControls() async throws -> Sight { Sight(app: nil, partial: true) }
    public func follow(_ target: OpenTarget) async {}
    public func settle(after seen: Sight) async {}
    public func changed(after seen: Sight, within cap: Duration) async -> Bool { false }
    public func waitForPage(after seen: Sight) async -> PageLoad.Waited? { nil }
    public func check() async throws {}
}

extension AgentRun {
    public enum Ending: Sendable, Equatable {
        /// The planner wrote `done`.
        case done(String?)
        /// The planner wrote `ask`: a question for the user, with any choices to offer.
        case asked(String, choices: [String])
        /// Every turn was used without a `done`.
        case outOfTurns
    }
}

public enum AgentError: Error, Sendable, Equatable, CustomStringConvertible {
    /// A password field or password manager is in front: nothing is looked at or sent.
    case privateScreen
    /// macOS is showing a password or permission prompt of its own: the user answers it.
    case systemPrompt
    /// The planner wrote nothing the agent could run.
    case nothingPlanned
    /// One reply ran past `AgentRun.mostLines` or `AgentRun.mostText`.
    case runaway
    /// The app it was asked to work in isn't running.
    case noApp(String)
    /// The user stopped it: a countdown, Esc, or their own input.
    case stopped
    /// Input was sent but Cua Driver never said it landed: sending it again could do it twice.
    case inputUnconfirmed
    case sendUnknown
    /// After steps ran, the planner's replies came back with no text at all.
    case plannerStopped

    public var description: String {
        switch self {
        case .privateScreen:
            "A password is in front, or secure typing is on (as with Terminal's Secure Keyboard Entry), "
                + "so Morse didn't look at the screen or send anything."
        case .systemPrompt:
            "macOS is showing a prompt, such as one for a password or a permission. Morse leaves those to you, "
                + "so it stopped. Answer it, then ask again."
        case .nothingPlanned: "The planner wrote no command Morse could run."
        case .runaway: "The planner's reply ran past what one turn may hold, so Morse stopped it."
        case .noApp(let name): "No running app is named \(name), so Morse didn't look or send anything."
        case .stopped: "Stopped."
        case .sendUnknown: SendResult.unknown.summary
        case .inputUnconfirmed:
            "Cua Driver stopped answering after a step was sent, so Morse can't tell whether it happened, "
                + "and stopped rather than send it again."
        case .plannerStopped: "The planner stopped replying. Check whether the task finished before trying again."
        }
    }

    /// One short line for the pill; `description` says the rest, in the chat.
    public var line: String {
        switch self {
        case .privateScreen: "Can't look while a password is in front"
        case .systemPrompt: "Answer the macOS prompt, then ask again"
        case .nothingPlanned: "The planner sent nothing to do"
        case .runaway: "The planner's reply ran too long"
        case .noApp(let name): "No app named \(name) is open"
        case .stopped: "Stopped"
        case .sendUnknown: "Check whether the message sent"
        case .inputUnconfirmed: "Cua Driver stopped answering"
        case .plannerStopped: "The planner stopped replying"
        }
    }

    /// The case alone, for the log: never the app's name `noApp` carries.
    public var name: String {
        switch self {
        case .privateScreen: "privateScreen"
        case .systemPrompt: "systemPrompt"
        case .nothingPlanned: "nothingPlanned"
        case .runaway: "runaway"
        case .noApp: "noApp"
        case .stopped: "stopped"
        case .sendUnknown: "sendUnknown"
        case .inputUnconfirmed: "inputUnconfirmed"
        case .plannerStopped: "plannerStopped"
        }
    }
}
