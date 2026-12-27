import CoreGraphics
import MorseContext

/// What a step is about to do on screen, for the companion cursor and the lit window. Read
/// from the command and the picture it was planned on: nothing new is captured or read for it,
/// and nothing of it is logged.
public struct Activity: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The pointer goes somewhere: a move, a drag, a field taking focus.
        case point
        /// A click or a press, at `point`.
        case click
        /// Keys or text go into the focused field.
        case type
        case scroll
        /// A fixed wait for the screen.
        case wait
    }

    public var kind: Kind
    /// Where it acts: global points, top-left origin, as Accessibility gives them. Nil when
    /// the step has no place of its own (keys without a named field, a wait).
    public var point: CGPoint?
    /// The named control's frame, when the step names one: the cursor stops at its edge.
    public var control: CGRect?
    /// The app and window it acts in, as Morse saw them.
    public var pid: Int32?
    public var window: CGRect?
    /// Every password field in the picture: nothing is drawn on or near them.
    public var secrets: [CGRect]
    /// The other controls in the picture: the face keeps off them.
    public var others: [CGRect]

    public init(
        _ kind: Kind, point: CGPoint? = nil, control: CGRect? = nil, pid: Int32? = nil, window: CGRect? = nil,
        secrets: [CGRect] = [], others: [CGRect] = []
    ) {
        self.kind = kind
        self.point = point
        self.control = control
        self.pid = pid
        self.window = window
        self.secrets = secrets
        self.others = others
    }

    /// What `command` will do, or nil for steps with nothing to show (open, say, show, ask, done, calendar).
    public static func of(_ command: AgentCommand, on observation: Sight) -> Activity? {
        func at(_ pixel: PixelPoint) -> CGPoint? { try? MacExecutor.point(pixel, observation) }
        let kind: Kind
        var point: CGPoint?
        var control: CGRect?
        switch command {
        case .move(let pixel): (kind, point) = (.point, at(pixel))
        case .click(let pixel, _, _), .double(let pixel): (kind, point) = (.click, at(pixel))
        case .drag(_, let end): (kind, point) = (.point, at(end))
        case .scroll(let pixel, _, _): (kind, point) = (.scroll, at(pixel))
        case .type, .press: kind = .type
        case .wait: kind = .wait
        case .pressControl(let number), .focus(let number), .typeInto(let number, _):
            guard let frame = observation.control(number)?.frame else { return nil }
            control = frame
            point = CGPoint(x: frame.midX, y: frame.midY)
            if case .pressControl = command {
                kind = .click
            } else if case .focus = command {
                kind = .point
            } else {
                kind = .type
            }
        case .open, .say, .show, .ask, .done, .calendar, .volume: return nil
        }
        if kind != .type && kind != .wait && point == nil { return nil }
        return Activity(
            kind, point: point, control: control, pid: observation.pid, window: observation.windowFrame,
            secrets: observation.controls.filter(\.secure).map(\.frame),
            others: observation.controls.filter { !$0.secure }.map(\.frame))
    }
}
