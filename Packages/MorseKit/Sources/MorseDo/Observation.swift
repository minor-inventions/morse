import Foundation
import MorseContext

/// What the agent saw before one planning turn: the newest frame of the whole display and
/// the target app's controls. In memory for the turn only; never logged.
public struct Observation: Sendable {
    /// The app the agent works in, by name.
    public var app: String?
    /// A JPEG of the display, or nil when Morse may not capture it.
    public var frame: Data?
    public var geometry: FrameGeometry?
    public var controls: [AppControl]
    /// Why something is missing, for the person running it: "no Screen Recording".
    public var gaps: [String]

    public init(
        app: String?, frame: Data? = nil, geometry: FrameGeometry? = nil, controls: [AppControl] = [],
        gaps: [String] = []
    ) {
        self.app = app
        self.frame = frame
        self.geometry = geometry
        self.controls = controls
        self.gaps = gaps
    }

    public func control(_ number: Int) -> AppControl? {
        controls.first { $0.number == number }
    }
}

/// Looks at the screen before each planning turn.
public protocol Observer: Sendable {
    func observe() async throws -> Observation
}

public enum AgentError: Error, Sendable, Equatable, CustomStringConvertible {
    /// A password field or password manager is in front: nothing is looked at or sent.
    case privateScreen
    /// The planner wrote nothing the agent could run.
    case nothingPlanned

    public var description: String {
        switch self {
        case .privateScreen: "A password is in front, so Morse didn't look at the screen or send anything."
        case .nothingPlanned: "The planner wrote no command Morse could run."
        }
    }
}
