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
    public private(set) var phase: Phase = .idle {
        didSet { if phase != oldValue { onChange?(phase) } }
    }
    /// The planner's latest `say`, shown under the step.
    public private(set) var said: String?
    public private(set) var chatProgress: ChatProgress?
    @ObservationIgnored private var waitNotice: Task<Void, Never>?
    public private(set) var waitingForResponse = false

    private func clearWait() {
        waitNotice?.cancel()
        waitNotice = nil
        waitingForResponse = false
    }

    /// An `ask` offers buttons or an empty list for an open question. Nil means no question.
    /// The question itself is `.finished`'s text.
    public private(set) var choices: [String]?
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
    /// Completed steps for the chat, even when a countdown owns the visible phase.
    public var onStep: ((String, ChatProgress) -> Void)?
    /// A guide mark the running request drew, for the app to put on screen.
    public var onShow: ((Pointing) -> Void)?

    /// Seconds a risky step waits.
    public static let countdown = 3
    /// The second Esc must come within this of the first.
    public static let escapeWindow: Duration = .milliseconds(1500)
    /// How long the ending stays up before the session goes idle.
    public static let linger: Duration = .seconds(3)

    private let clock: any Sleeper
    private let responseClock: any Sleeper
    private var work: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private var disarm: Task<Void, Never>?
    /// The countdown's current second, and whether the action button cut it short.
    private var tick: Task<Void, any Error>?
    private var hurried = false
    private var expires: ContinuousClock.Instant?
    private var approved: UUID?

    public var pendingReview: SendReview? {
        guard case .confirming(let step) = phase else { return nil }
        return step.review
    }

    /// Bind the first keystroke or the start of recognition to this question, not just its run.
    public var replyID: UUID? { pendingReview?.id ?? runningID }

    @discardableResult
    public func approve(_ id: UUID) -> Bool {
        guard pendingReview?.id == id, let expires, clock.now < expires, approved == nil else { return false }
        approved = id
        tick?.cancel()
        return true
    }

    public enum Answer: Equatable { case handled, correction, stale }

    public func answerReview(_ text: String, to id: UUID) -> Answer {
        guard pendingReview?.id == id else { return .stale }
        if SendReview.approves(text) { return approve(id) ? .handled : .stale }
        let answer = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if ["stop", "cancel", "no", "don't send", "don’t send", "keep draft", "never mind"].contains(answer) {
            escape()
            return .handled
        }
        if ["yes", "yeah", "ok", "okay", "sure"].contains(answer) { return .handled }
        return .correction
    }
    private var escaped: ContinuousClock.Instant?
    /// Each run's id, so a late event from a stopped run changes nothing.
    private var current = UUID()
    private var replies: RunReplies?

    /// Bind the draft to the run it was started in, including while dictation finishes.
    public var runningID: UUID? { phase.isRunning && stoppingID == nil ? current : nil }
    public private(set) var stoppingID: UUID?

    /// Invalidate callbacks immediately, but keep the Stop control pending until the worker exits.
    @discardableResult
    public func requestStop(_ id: UUID) -> Bool {
        guard runningID == id else { return false }
        if case .confirming = phase { return false }
        let pending = work
        let progress = chatProgress
        stopRun()
        stoppingID = id
        chatProgress = progress
        Task { [weak self] in
            await pending?.value
            guard let self, stoppingID == id else { return }
            stoppingID = nil
            end(.stopped("Stopped"))
        }
        return true
    }

    /// False if the task finished or was replaced. Keep the draft in that case.
    public func reply(_ text: String, to id: UUID) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, runningID == id, let replies else { return false }
        guard replies.submit(text) else { return false }
        tick?.cancel()
        clearWait()
        chatProgress = nil
        said = nil
        phase = .thinking(text)
        return true
    }

    public init(clock: any Sleeper = RealSleeper(), responseClock: any Sleeper = RealSleeper()) {
        self.responseClock = responseClock
        self.clock = clock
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

    /// A read-only answer shares cancellation, speech and the ending timer with
    /// computer tasks, but has neither an executor nor a correction channel.
    public func answer(_ task: String, generate: @escaping @MainActor () async -> String) {
        stopRun()
        ending?.cancel()
        let id = current
        said = nil
        choices = nil
        firstAction = nil
        failure = nil
        failureDetail = nil
        phase = .thinking(task)
        work = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let text = await generate()
            guard let self, current == id, !Task.isCancelled else { return }
            work = nil
            end(.finished(text))
        }
    }

    public func answerPreview(_ summary: String) {
        guard runningID != nil, replies == nil, !escapeArmed else { return }
        said = summary
        chatProgress = .preview(summary)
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
        let replies = RunReplies()
        self.replies = replies
        said = nil
        choices = nil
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
                    case .requested:
                        clearWait()
                        waitNotice = Task { [weak self, responseClock] in
                            try? await responseClock.sleep(for: .seconds(3))
                            guard !Task.isCancelled, let self, self.current == id else { return }
                            self.waitingForResponse = true
                        }
                    case .firstText, .replyEnded: clearWait()
                    case .observed(let seen, _, _, _): observation = seen
                    case .ran(.say(let words), _, _, _):
                        if !words.allSatisfy(\.isWhitespace) { chatProgress = .caption(words) }
                    case .ran(let command, _, _, _):
                        if firstAction == nil, Self.acts(command) { firstAction = clock.now - released }
                        if case .done = command { continue }
                        if case .ask = command { continue }
                        completed(command, on: observation)
                    default: break
                    }
                }
            }
            let result: Result<AgentRun.Ending, any Error>
            do {
                result = .success(
                    try await RunReplies.$current.withValue(replies) {
                        try await run.run { sink.yield($0) }
                    })
            } catch {
                result = .failure(error)
            }
            sink.finish()
            await reader.value
            self?.finish(result, run: id)
        }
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
        if case .confirming = phase { return }
        chatProgress = progress
        phase = .acting(preview)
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
        guard runningID != nil else { return }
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

    /// The user clicked or typed while Morse was acting: they have the Mac back.
    public func takeOver() {
        guard phase.isRunning else { return }
        stop("You took over")
    }

    /// Stops the run (and any countdown) and shows why.
    public func stop(_ why: String = "Stopped") {
        guard runningID != nil else { return }
        stopRun()
        end(.stopped(why))
    }

    /// Shows `phase` with no run behind it: for the app's snapshots of each state.
    public func preview(_ phase: Phase, said: String? = nil, escapeArmed: Bool = false, choices: [String]? = nil) {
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
        stoppingID = nil
        current = UUID()
        replies = nil
        clearWait()
        chatProgress = nil
        work?.cancel()
        work = nil
        tick?.cancel()
        tick = nil
        expires = nil
        approved = nil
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

    /// Clicking the action button runs the step at once.
    public func goNow() {
        guard case .confirming = phase, pendingReview == nil else { return }
        hurried = true
        tick?.cancel()
    }

    /// The countdown: `countdown` seconds, one tick a second, unless the user acts sooner.
    /// False when stopped meanwhile.
    private func confirm(_ confirmation: Confirmation, run: UUID) async -> Bool {
        if let review = confirmation.review {
            guard current == run, phase.isRunning, replies?.pending != true else { return false }
            var step = Countdown(target: "Send", remaining: 0, place: confirmation.place, app: confirmation.app)
            step.review = review
            let deadline = clock.now + SendReview.lifetime
            expires = deadline
            approved = nil
            let wait = Task { [clock] in try await clock.sleep(for: deadline - clock.now) }
            tick = wait
            phase = .confirming(step)
            await withTaskCancellationHandler {
                _ = await wait.result
            } onCancel: {
                wait.cancel()
            }
            guard current == run else { return false }
            tick = nil
            expires = nil
            defer { approved = nil }
            guard pendingReview?.id == review.id, replies?.pending != true, !Task.isCancelled else { return false }
            guard approved == review.id, clock.now < deadline else {
                stop("Draft left unsent")
                return false
            }
            let words = StepWords.goingAhead("Send")
            onStep?(words, .step(words))
            phase = .acting("Checking draft…")
            return true
        }
        hurried = false
        for remaining in stride(from: Self.countdown, to: 0, by: -1) {
            guard current == run, phase.isRunning, replies?.pending != true else { return false }
            phase = .confirming(
                Countdown(
                    target: confirmation.target, remaining: remaining, place: confirmation.place,
                    action: confirmation.action, app: confirmation.app))
            guard replies?.pending != true else { return false }
            // Its own task, so the action button can end this second without stopping the run.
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
        onStep?(step, .step(step))
        chatProgress = .step(step)
        phase = .acting(step)
        return true
    }

    private func finish(_ result: Result<AgentRun.Ending, any Error>, run: UUID) {
        guard current == run else { return }
        work = nil
        replies = nil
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

    private func end(_ last: Phase) {
        disarm?.cancel()
        escaped = nil
        escapeArmed = false
        clearWait()
        chatProgress = nil
        phase = last
        ending?.cancel()
        ending = Task { [weak self, clock] in
            try? await clock.sleep(for: Self.linger)
            guard !Task.isCancelled, let self, !phase.isRunning else { return }
            if case .listening = phase { return }
            phase = .idle
        }
    }
}
