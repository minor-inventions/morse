import Foundation

/// window is issued by the driver for an actual AX window, never derived from its title.
public struct ControlScene: Sendable, Equatable {
    public let window: UUID
    public let pid: Int32
    public let app: String
    public let targets: [ControlTarget]
    public let applications: [String]
    var picture: CuaImage?
    var supportsCua = false

    public init(window: UUID, pid: Int32, app: String, targets: [ControlTarget], applications: [String] = []) {
        self.window = window
        self.pid = pid
        self.app = app
        self.targets = targets
        self.applications = applications
    }

    func sameWindow(as previous: Self) -> Bool {
        window == previous.window && pid == previous.pid && app == previous.app
    }

    /// Both endpoints must still be unique in the same window. For numbered
    /// choices the order of every item is part of the user's selection.
    func validate(_ step: ControlStep, against original: Self, numbered: Bool = false) throws {
        guard sameWindow(as: original), supportsCua == original.supportsCua else { throw ControlIssue.changed }
        if numbered && targets != original.targets { throw ControlIssue.changed }
        for item in [step.target, step.destination].compactMap({ $0 }) {
            guard targets.contains(item), (numbered || targets.filter({ $0.matches(item.name) }).count == 1)
            else { throw ControlIssue.changed }
        }
    }
}

public struct ControlReceipt: Sendable {
    public let message: String
    public let verified: Bool
    public let openedPID: Int32?
    private(set) var arrangedFrame: CGRect?

    init(arrangedFrame: CGRect) {
        self.init("Window arranged", verified: true)
        self.arrangedFrame = arrangedFrame
    }

    public init(_ message: String, verified: Bool, openedPID: Int32? = nil) {
        self.message = message
        self.verified = verified
        self.openedPID = openedPID
    }
}

public enum ControlRead: Equatable, Sendable {
    case application, window, controls, visual
}

@MainActor
public protocol ControlDesktop: AnyObject {
    var allowsPicture: Bool { get }
    func observe(_ scope: ControlRead) async throws -> ControlScene
    func perform(_ step: ControlStep, in scene: ControlScene) async throws -> ControlReceipt
    func clear()
}

extension ControlDesktop {
    public var allowsPicture: Bool { false }
    public func clear() {}
}

public enum ControlIssue: Error, Equatable, Sendable {
    case cancelled, question, picture, needsCua
    case accessibility, privateWindow, changed, unavailable, noMatch, ambiguous, disabled, noField
    case unsupported, appNotFound, incomplete, interrupted, noSpeech, microphone, speech, provider, limit, driver

    public var message: String {
        switch self {
        case .cancelled: "Cancelled"
        case .picture: "Allow a window picture to find drawn controls"
        case .needsCua: "This command needs Cua Driver"
        case .question: "Use Ask for questions, or type a command"
        case .accessibility: "Allow Accessibility to control this app"
        case .privateWindow: "Control is off in private fields and apps"
        case .changed: "The window changed. Try again."
        case .unavailable: "Bring the app you want to the front"
        case .noMatch: "I couldn’t find that control"
        case .ambiguous: "More than one control has that name"
        case .disabled: "That control is disabled"
        case .noField: "Click a text field first"
        case .unsupported: "Try “Open Notes” or “Scroll down”"
        case .appNotFound: "Use the full name of an installed app"
        case .incomplete: "I couldn’t check the whole window"
        case .interrupted: "Paused when you took over"
        case .noSpeech: "I didn’t hear anything"
        case .microphone: "Allow microphone access or type instead"
        case .speech: "Speech is unavailable. Type instead."
        case .provider: "I couldn’t get a usable step"
        case .limit: "Let’s start a new request"
        case .driver: "The control didn’t respond. Check the app."
        }
    }
}

public struct ControlReview: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public let step: ControlStep
    public let app: String
    public let provider: String?
    public var continues = false
}

/// When an app can't report the result of a shortcut or click, the user
/// can confirm it. This token can only move on to another review.
public struct ControlCheckpoint: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public let title: String
    public let provider: String?
}

public enum ControlState: Sendable, Equatable {
    case ready
    case reading, looking
    case planning(String)
    case choosing(ControlChoices)
    case review(ControlReview)
    case checking(ControlCheckpoint)
    case performing(String)
    case pointing(ControlTarget)
    case finished(String)
    case uncertain(String)
    case failed(ControlIssue)
}
