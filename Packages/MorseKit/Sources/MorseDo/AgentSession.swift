import Foundation
import MorseCore
import MorseModels
import Observation

/// One spoken request carried out on the Mac, as the app shows it: the run's steps, the
/// countdown before a step that could send, delete or pay, and the ways to stop it (Esc
/// twice, Esc once during a countdown, or the user's own input). The app draws `phase`;
/// anything else that shows the session (Guide mode, the chat) reads the same phases.
@MainActor
@Observable
public final class AgentSession {
    public enum Phase: Equatable, Sendable {
        case idle
        /// The key is held: what's been heard so far.
        case listening(String)
        /// Looking and asking the planner, before the first step.
        case thinking(String)
        /// Carrying out steps: the latest, as the user reads it ("Opening mail.google.com").
        case acting(String)
        /// A step that could send, delete or pay, about to run unless stopped.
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
        /// Whole seconds left.
        public var remaining: Int
        /// Where the target is on screen (global points, top left), when known: the
        /// countdown shows there as well as in the pill.
        public var place: CGRect?
        /// What happens to `target`: "press", or "replace the text in".
        public var action: String

        public init(target: String, remaining: Int, place: CGRect? = nil, action: String = "press") {
            self.target = target
            self.remaining = remaining
            self.place = place
            self.action = action
        }

        /// The same countdown at the same second. Where it shows is only for drawing.
        public static func == (a: Self, b: Self) -> Bool {
            a.target == b.target && a.remaining == b.remaining && a.action == b.action
        }
    }

    public private(set) var phase: Phase = .idle {
        didSet { if phase != oldValue { onChange?(phase) } }
    }
    /// The planner's latest `say`, shown under the step.
    public private(set) var said: String?
    /// The latest readable event in run order. Only the live chat uses the full step.
    public enum ChatProgress: Equatable, Sendable { case step(String), caption(String) }
    public private(set) var chatProgress: ChatProgress?
    /// When the run ended on `ask`: the answers to offer as buttons (none for an open
    /// question). The question itself is `.finished`'s text.
    public private(set) var choices: [String] = []
    /// Whether one Esc came within `escapeWindow`: the next one stops.
    public private(set) var escapeArmed = false
    /// From the key's release (`start`'s `released`) to the first step carried out.
    public private(set) var firstAction: Duration?
    /// What ended the last run that failed, by kind only (`AgentError.inputUnconfirmed`,
    /// `URLError -1005`), never its words: for the log.
    public private(set) var failure: String?
    /// What the last failure means in full, when `.failed`'s one line for the pill leaves
    /// some out: for the chat.
    public private(set) var failureDetail: String?
    public var onChange: ((Phase) -> Void)?
    /// A guide mark the running request drew, for the app to put on screen.
    public var onShow: ((Pointing) -> Void)?

    /// Seconds a risky step waits.
    public static let countdown = 3
    /// The second Esc must come within this of the first.
    public static let escapeWindow: Duration = .milliseconds(1500)
    /// How long the ending stays up before the session goes idle.
    public static let linger: Duration = .seconds(3)

    private let clock: any Sleeper
    private var work: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private var disarm: Task<Void, Never>?
    /// The countdown's current second, and whether "Now" cut it short.
    private var tick: Task<Void, any Error>?
    private var hurried = false
    private var escaped: ContinuousClock.Instant?
    /// Each run's id, so a late event from a stopped run changes nothing.
    private var current = UUID()

    public init(clock: any Sleeper = RealSleeper()) {
        self.clock = clock
    }

    /// What the run needs from the session: the countdown, and where `say` lines and guide
    /// marks go.
    public struct Hooks: Sendable {
        public let confirm: @Sendable (Confirmation) async -> Bool
        public let say: @Sendable (String) -> Void
        public let show: @Sendable (Pointing) -> Void
    }

    public func listening(_ heard: String) {
        guard !phase.isRunning else { return }
        ending?.cancel()
        phase = .listening(heard)
    }

    /// Nothing was said, or the take failed before a task: back to idle.
    public func cancelListening() {
        if case .listening = phase { phase = .idle }
    }

    /// Carries out `task`, with the run `make` builds around the session's hooks. `released`
    /// is when the key went up, for the latency to the first step.
    public func start(
        _ task: String, released: ContinuousClock.Instant = .now, make: (Hooks) -> AgentRun
    ) {
        stopRun()
        ending?.cancel()
        let id = UUID()
        current = id
        said = nil
        choices = []
        firstAction = nil
        failure = nil
        failureDetail = nil
        escapeArmed = false
        phase = .thinking(task)
        let hooks = Hooks(
            confirm: { [weak self] confirmation in await self?.confirm(confirmation, run: id) ?? false },
            say: { [weak self] text in Task { @MainActor in self?.heard(text, run: id) } },
            show: { [weak self] pointing in Task { @MainActor in self?.shown(pointing, run: id) } })
        let run = make(hooks)
        let (events, sink) = AsyncStream<AgentRun.Event>.makeStream()
        work = Task { [weak self] in
            let reader = Task { @MainActor [weak self] in
                var observation: Sight?
                for await event in events {
                    guard let self, current == id else { continue }
                    switch event {
                    case .observed(let seen, _, _, _): observation = seen
                    case .ran(.say(let words), _, _, _):
                        if !words.allSatisfy(\.isWhitespace) { chatProgress = .caption(words) }
                    case .ran(let command, _, _, _):
                        if firstAction == nil, Self.acts(command) { firstAction = clock.now - released }
                        // The chat follows actions and captions in event order. The pill keeps both.
                        if case .done = command { continue }
                        if case .ask = command { continue }
                        // A step that ran before the countdown, read late, never covers it.
                        if case .confirming = phase { continue }
                        chatProgress = .step(StepWords.describe(command, observation, preview: false))
                        phase = .acting(StepWords.describe(command, observation))
                    default: break
                    }
                }
            }
            let result: Result<AgentRun.Ending, any Error>
            do {
                result = .success(try await run.run { sink.yield($0) })
            } catch {
                result = .failure(error)
            }
            sink.finish()
            await reader.value
            self?.finish(result, run: id)
        }
    }

    /// The take ended without a task to run (nothing heard, no planner set up): say why, in
    /// one short line, and in full when that leaves something out.
    public func couldNotStart(_ why: String, detail: String? = nil) {
        guard !phase.isRunning else { return }
        stopRun()
        failure = nil
        failureDetail = detail
        end(.failed(why))
    }

    /// Esc: stops a countdown at once; otherwise the second within `escapeWindow` stops the run.
    public func escape() {
        guard phase.isRunning else { return }
        if case .confirming(let countdown) = phase {
            return stop("Stopped before \(countdown.target)")
        }
        if let escaped, clock.now - escaped <= Self.escapeWindow {
            return stop("Stopped")
        }
        let armed = clock.now
        escaped = armed
        escapeArmed = true
        // Past the window the next Esc arms again, so the capsule stops saying it would stop.
        disarm?.cancel()
        disarm = Task { [weak self, clock] in
            try? await clock.sleep(for: Self.escapeWindow)
            guard !Task.isCancelled, let self, escaped == armed else { return }
            escaped = nil
            escapeArmed = false
        }
    }

    /// What the user sees happen on screen: a step that acts, an open or a guide mark. Not
    /// `say`, `wait` or `done`.
    static func acts(_ command: AgentCommand) -> Bool {
        if case .open = command { return true }
        return command.looks
    }

    /// The user clicked or typed while Morse was acting: they have the Mac back.
    public func takeOver() {
        guard phase.isRunning else { return }
        stop("You took over")
    }

    /// Stops the run (and any countdown) and shows why.
    public func stop(_ why: String = "Stopped") {
        guard phase.isRunning else { return }
        stopRun()
        end(.stopped(why))
    }

    /// Shows `phase` with no run behind it: for the app's snapshots of each state.
    public func preview(_ phase: Phase, said: String? = nil, escapeArmed: Bool = false, choices: [String] = []) {
        stopRun()
        ending?.cancel()
        self.said = said
        self.choices = choices
        self.escapeArmed = escapeArmed
        self.phase = phase
    }

    /// Back to idle now, without waiting out the ending.
    public func dismiss() {
        stopRun()
        ending?.cancel()
        phase = .idle
    }

    private func stopRun() {
        current = UUID()
        chatProgress = nil
        work?.cancel()
        work = nil
        tick?.cancel()
        tick = nil
        disarm?.cancel()
        escaped = nil
        escapeArmed = false
    }

    private func heard(_ text: String, run: UUID) {
        guard current == run else { return }
        said = text
    }

    /// A mark from a run that's been stopped or replaced is never drawn.
    private func shown(_ pointing: Pointing, run: UUID) {
        guard current == run, phase.isRunning else { return }
        onShow?(pointing)
    }

    /// "Now", during a countdown: the step goes ahead at once.
    public func goNow() {
        guard case .confirming = phase else { return }
        hurried = true
        tick?.cancel()
    }

    /// The countdown: `countdown` seconds, one tick a second, unless "Now" ends it sooner.
    /// False when stopped meanwhile.
    private func confirm(_ confirmation: Confirmation, run: UUID) async -> Bool {
        hurried = false
        for remaining in stride(from: Self.countdown, to: 0, by: -1) {
            guard current == run, phase.isRunning else { return false }
            phase = .confirming(
                Countdown(
                    target: confirmation.target, remaining: remaining, place: confirmation.place,
                    action: confirmation.action))
            // Its own task, so "Now" can end this second without stopping the run.
            let second = Task { [clock] in try await clock.sleep(for: .seconds(1)) }
            tick = second
            do {
                try await withTaskCancellationHandler {
                    try await second.value
                } onCancel: {
                    second.cancel()
                }
            } catch {
                guard hurried, current == run else { return false }
            }
            if hurried { break }
        }
        tick = nil
        guard current == run, case .confirming = phase else { return false }
        let step = StepWords.goingAhead(confirmation.target)
        chatProgress = .step(step)
        phase = .acting(step)
        return true
    }

    private func finish(_ result: Result<AgentRun.Ending, any Error>, run: UUID) {
        guard current == run else { return }
        work = nil
        if case .failure(let error) = result { failure = Self.kind(error) }
        // The pill gets one short line; the chat, the whole of it.
        switch result {
        case .success(.done(let summary)): end(.finished(summary ?? said))
        case .success(.asked(let question, let offered)):
            choices = offered
            end(.finished(question))
        case .success(.outOfTurns):
            failureDetail = "Morse couldn't finish it. Try saying it another way."
            end(.failed("Morse couldn't finish it"))
        case .failure(let error as AgentError) where error == .stopped: end(.stopped("Stopped"))
        case .failure(is CancellationError): end(.stopped("Stopped"))
        case .failure(let error as AgentError):
            failureDetail = error.description
            end(.failed(error.line))
        case .failure(let error as AssistantError): end(.failed(error.spoken(provider: "The planner")))
        case .failure:
            failureDetail = "Something went wrong, so Morse stopped."
            end(.failed("Something went wrong"))
        }
    }

    /// An error's type and case, without what it carries (an app's name, a message).
    static func kind(_ error: any Error) -> String {
        if let error = error as? AgentError { return "AgentError." + error.name }
        if let error = error as? URLError { return "URLError \(error.code.rawValue)" }
        let type = String(describing: Swift.type(of: error))
        let mirror = Mirror(reflecting: error)
        guard mirror.displayStyle == .enum else { return type }
        // A case with a payload names itself here; one without does through its description
        // when that's one word (its name), never a sentence written for people.
        if let label = mirror.children.first?.label { return type + "." + label }
        let name = String(describing: error)
        return name.count <= 40 && name.allSatisfy(\.isLetter) ? type + "." + name : type
    }

    private func end(_ last: Phase) {
        disarm?.cancel()
        escaped = nil
        escapeArmed = false
        chatProgress = nil
        phase = last
        ending = Task { [weak self, clock] in
            try? await clock.sleep(for: Self.linger)
            guard !Task.isCancelled, let self, !phase.isRunning else { return }
            if case .listening = phase { return }
            phase = .idle
        }
    }
}

/// The pill and history use short previews. Only the live chat shows the full step.
public enum StepWords {
    /// The step a countdown let through: kept in sight in the chat after the run.
    public static func goingAhead(_ target: String) -> String { "Going ahead: \(target)" }
    public static func isGoingAhead(_ step: String) -> Bool { step.hasPrefix("Going ahead: ") }

    public static func describe(_ command: AgentCommand, _ observation: Sight?, preview: Bool = true) -> String {
        switch command {
        case .open(.web(let url)): "Opening \(url.host ?? "the page")"
        case .open(.mail): "Starting an email"
        case .open(.app(let name)): "Opening \(name)"
        case .click, .double: "Clicking"
        case .move: "Pointing"
        case .drag: "Dragging"
        case .scroll: "Scrolling"
        case .type(let text), .typeInto(_, let text): "Typing “\(line(text, preview))”"
        case .press(let chord): "Pressing \(chord.written)"
        case .pressControl(let number):
            observation?.control(number)?.label.map { "Pressing “\(line($0, preview))”" } ?? "Pressing a button"
        case .focus: "Choosing a field"
        case .wait: "Waiting for the screen"
        case .say(let text), .ask(let text, _): text
        case .show(let mark): mark.described(observation, preview: preview)
        case .done: "Done"
        }
    }

    static func line(_ text: String, _ preview: Bool) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        return !preview || line.count <= 32 ? line : String(line.prefix(31)) + "…"
    }
}
