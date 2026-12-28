import Foundation

extension AgentSession {
    /// The latest readable event in run order. Only typing keeps full words in local history.
    public enum ChatProgress: Equatable, Sendable {
        case thinking, waiting, preview(String), step(String), caption(String), typing(String)
    }
    /// What the user sees happen on screen: a step that acts, an open or a guide mark. Not
    /// `say`, `wait` or `done`.
    static func acts(_ command: AgentCommand) -> Bool {
        if case .open = command { return true }
        return command.looks
    }

    /// What the run needs from the session: the countdown, and where `say` lines and guide
    /// marks go.
    public struct Hooks: Sendable {
        public let confirm: @Sendable (Confirmation) async -> Bool
        public let say: @Sendable (String) -> Void
        public let show: @Sendable (Pointing) -> Void
    }

    /// An event can arrive after the next step has already asked to count down.
    /// Record it once without replacing the countdown or waiting for another phase.
    func completed(_ command: AgentCommand, on observation: Sight?) {
        let preview = StepWords.describe(command, observation)
        let full = StepWords.describe(command, observation, preview: false)
        let progress: ChatProgress =
            switch command {
            case .type, .typeInto: .typing(full)
            default: .step(full)
            }
        onStep?(preview, progress)
        if isPaused { return }
        if case .confirming = phase { return }
        chatProgress = progress
        phase = .acting(preview)
    }

    /// Presentation only. Keep the actual last step and caption intact.
    public var displayedProgress: ChatProgress? {
        guard !escapeArmed, phase.isRunning else { return nil }
        if waitingForResponse { return .waiting }
        if let chatProgress { return chatProgress }
        if case .thinking = phase { return .thinking }
        return nil
    }

    public enum Phase: Equatable, Sendable {
        case idle
        /// The key is held: what's been heard so far.
        case listening(String)
        /// Looking and asking the planner, before the first step.
        case thinking(String)
        /// Carrying out steps: the latest, as the user reads it ("Opening mail.google.com").
        case acting(String)
        /// A draft awaiting approval or a timed step the user can stop.
        case confirming(Countdown)
        /// The planner wrote `done`, with its summary.
        case finished(String?)
        case failed(String)
        /// Stopped by the user, and how.
        case stopped(String)

        public var isRunning: Bool {
            switch self {
            case .thinking, .acting, .confirming: true
            default: false
            }
        }
    }

    public struct Countdown: Equatable, Sendable {
        /// What the step acts on: "Send".
        public var target: String
        public var review: SendReview?
        /// Whole seconds left for a timed step. Zero for a draft review.
        public var remaining: Int
        /// Where the target is on screen (global points, top left), when known: the
        /// countdown shows there as well as in the pill.
        public var place: CGRect?
        public var action: Confirmation.Action

        /// The app that owns the target, when known.
        public var app: String

        public init(
            target: String, remaining: Int, place: CGRect? = nil, action: Confirmation.Action = .named, app: String = ""
        ) {
            self.target = target
            self.remaining = remaining
            self.place = place
            self.action = action
            self.app = app
        }

        /// The same countdown at the same second. Where it shows is only for drawing.
        public static func == (a: Self, b: Self) -> Bool {
            a.target == b.target && a.remaining == b.remaining && a.action == b.action && a.app == b.app
                && a.review == b.review
        }
    }
}
