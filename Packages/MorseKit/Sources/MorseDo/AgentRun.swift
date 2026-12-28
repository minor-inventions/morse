import Foundation
import MorseModels
import MorseSearch

/// One request carried out: look, ask the planner, and run each command line the moment it
/// is complete, while the planner writes the next; then look again, until a `done` or the
/// turns run out.
public struct AgentRun: Sendable {
    public let task: String
    /// The user's own words, when `task` carries more (earlier requests).
    let said: String
    public let planner: (any Planner)?
    public let observer: any Observer
    public let executor: any CommandExecutor
    /// Planning turns, each with a fresh look. A turn interrupted by the user is replaced.
    public let turns: Int
    public let log: StepLog?
    /// When the key went up, if the run came from one: timings count from it.
    public let released: ContinuousClock.Instant?
    /// `just live-do`'s record of each step in words; nil everywhere else.
    public let trace: LiveTrace?
    /// A request `QuickCommand` reads ("open gmail") is opened at once, with no look or planner, and one that
    /// names a control ("click Reply") is pressed after the look (`NamedPress`).
    public let quick: Bool
    let workflow: Workflow.Replay?
    let richAnswer: Bool
    /// Read when a model is asked, not when the run starts: the list may still be on its way.
    public typealias Apps = @Sendable () async -> [String]
    let apps: Apps
    let appSearch: AppSearch?
    public typealias ShowFiles = @MainActor @Sendable (FileRequest) -> Void
    let showFiles: ShowFiles?
    /// Lines one reply may hold before the run stops it: a turn is a handful of commands,
    /// and a reply that repeats itself would otherwise go on costing (and, live, typing).
    public static let mostLines = 40
    public static let mostText = 16_000

    public init(
        task: String, said: String? = nil, planner: (any Planner)?, observer: any Observer,
        executor: any CommandExecutor,
        turns: Int = 1,
        log: StepLog? = nil, released: ContinuousClock.Instant? = nil, trace: LiveTrace? = nil, quick: Bool = true,
        appSearch: AppSearch? = nil, richAnswer: Bool = false, apps: @escaping Apps = { [] },
        showFiles: ShowFiles? = nil, workflow: Workflow.Replay? = nil
    ) {
        self.workflow = workflow
        self.apps = apps
        self.richAnswer = richAnswer
        self.task = task
        self.said = said ?? task
        self.planner = planner
        self.observer = observer
        self.executor = executor
        self.turns = max(1, turns)
        self.log = log
        self.released = released
        self.trace = trace
        self.quick = quick
        self.appSearch = appSearch
        self.showFiles = showFiles
    }

    /// What happened, as it happens. `at` and `took` are milliseconds, `at` after the run started
    /// (or after `released`).
    public enum Event: Sendable {
        case observed(Sight, turn: Int, at: Int, took: Int)
        case requested(turn: Int, at: Int)
        case firstText(turn: Int, at: Int)
        case ran(AgentCommand, line: String, effect: String, at: Int)
        case refused(AgentCommand, line: String, StepRefusal, at: Int)
        case unreadable(line: String, LineError, at: Int)
        case replyEnded(turn: Int, at: Int)
    }

    public func run(_ report: @escaping @Sendable (Event) -> Void) async throws -> Ending {
        var state = State(run: self, report: report)
        await executor.calendar?.begin()
        // An early look the run never took (a quick command, a stop) stops reading.
        defer { (observer as? LookAhead)?.cancel() }
        let result: Result<Ending, any Error>
        do {
            result = .success(try await LiveTrace.$current.withValue(trace) { try await run(&state) })
        } catch let delivery as SendResult {
            result = delivery == .unknown ? .failure(AgentError.sendUnknown) : .success(.done(delivery.summary))
        } catch { result = .failure(error) }
        RunReplies.current?.close()
        await state.session?.close()
        state.mark(.ended)
        return try result.get()
    }

    private func run(_ state: inout State) async throws -> Ending {
        let replies = RunReplies.current
        if released != nil { state.mark(.transcribed) }
        if let workflow { return try await workflow.perform(in: self) }
        if quick, let shortcut = BrowserShortcut.parse(task) {
            guard task == said, !executor.answersOnly else {
                return .asked("Please ask for a browser action on its own.", choices: [])
            }
            return try await state.navigate(shortcut)
        }
        // Screen reviews disable action shortcuts, but can still answer a read-only question.
        if quick || executor.answersOnly, let ending = try await state.checkboxAnswer() { return ending }
        if quick, let ending = try await shortcut(&state) { return ending }
        guard let planner else { return try await state.localPress() }
        state.session = (planner as? any SessionPlanner)?.openSession()
        // Retry an unusable reply once, until a step runs again, without charging a turn.
        var reasked = false
        var turn = 0
        var corrections: [String] = []
        // What the last look saw, when steps ran on it since: the next look waits for the screen.
        var acted: Sight?
        // The same, a `wait` after them or not: what the next look is compared with.
        var before: Sight?
        var lookedUp = quick ? calendarLookup() : nil  // A calendar question is looked up before the first call.
        var byName = quick && !executor.answersOnly
        // If a reply races the last turn, either take it or tell the composer it was too late.
        while turn < turns || replies?.finishIfEmpty() == false {
            try Task.checkCancellation()
            let manual = try await replies?.waitForResume() == true
            let moved = try await replies?.waitForPointer() == true
            let resumed = manual || moved
            if resumed {
                acted = nil
                before = nil
                state.expecting = nil
                state.performed = 0
                state.memo.talked = false
                let reason = moved ? "Pointer moved." : "User resumed."
                state.keep("(\(reason) Check progress on the fresh screen. Never repeat an earlier action.)")
                await state.session?.close()
                state.session = (planner as? any SessionPlanner)?.openSession()
            }
            turn += 1
            state.turn = turn
            let stillLoading = try await state.settled(after: acted, observer)
            if replies?.paused == true {
                turn -= 1
                continue
            }
            let looking = state.clock.now
            var looked = try await observer.observe()
            looked.stillLoading = stillLoading
            let observation = looked
            try Task.checkCancellation()
            let took = State.ms(state.clock.now - looking)
            if moved,
                observation.resumeWindow == nil || observation.front != nil || observation.picture == nil
                    || observation.partial
            {
                return .asked("I lost sight of the target. Can you check progress?", choices: [])
            }
            if resumed, !state.interruption.resume(on: observation, allowFirst: moved && !manual) {
                if moved {
                    return .asked("I couldn’t verify the window or last action. What’s left to do?", choices: [])
                }
                return .done("I couldn’t verify the window or an earlier action. Check progress before trying again.")
            }
            if replies?.paused == true {
                turn -= 1
                continue
            }
            replies?.pointerTarget = moved ? observation.resumeWindow : nil
            state.interruption.observed(observation)
            if let before { state.compare(before, observation) }
            state.record(.observe, took: took) { [turn] in .observed(observation, turn: turn, at: $0, took: took) }
            let executor = self.executor
            Task { await executor.prepare(observation) }
            if state.uncheckedWrite {
                return .asked("I couldn’t verify the change. Can you check the control before continuing?", choices: [])
            }
            if byName {
                byName = false
                switch try await state.pressNamed(said, on: observation) {
                case .done(let ending): return ending
                case .plan: break
                case .lookAgain(let tally):
                    acted = tally.settleTarget(observation)
                    before = tally.changed ? observation : nil
                    turn -= 1
                    continue
                }
            }
            if case .some(let summary) = try await state.finishExpected(on: observation) { return .done(summary) }
            if let changes = replies?.take(), !changes.isEmpty {
                guard !state.interruption.uncertain else {
                    return .done("An earlier action may have happened. Check before trying again.")
                }
                state.navigation = NavigationHistory()
                corrections += changes
                state.typing.request(changes.joined(separator: " "))
                // An earlier step alone cannot satisfy a later request.
                (state.performed, state.memo.talked) = (0, false)
            }
            state.firstRequest = turn == 1 && !resumed && corrections.isEmpty && state.steps.isEmpty
            if state.firstRequest, let ending = try await state.directEdit(on: observation) { return ending }
            replies?.beginPlanning()
            let request = try await state.request(
                observation, planner: planner, corrections: corrections, lookingUp: &lookedUp)
            let reply = try await read(request, planner: planner, on: observation, state: &state)
            state.navigation.finishTurn(reply.tally)
            acted = reply.tally.settleTarget(observation)
            before = reply.tally.changed ? observation : nil
            if case .finished(let summary) = reply.outcome { return .done(summary) }
            if case .asked(let question, let choices) = reply.outcome { return .asked(question, choices: choices) }
            // A correction or refusal abandons the stream. Never reuse its tail on a fresh look.
            if reply.outcome == .lookAgain, let planner = planner as? any SessionPlanner {
                await state.session?.close()
                state.session = replies?.paused == true ? nil : planner.openSession()
            }
            state.record(.reply) { [turn] in .replyEnded(turn: turn, at: $0) }
            if state.uncheckedWrite {
                // Allow the settling observation even when the write used the final turn.
                turn -= 1
                continue
            }
            let tally = reply.tally
            let noLinesAfterSteps = reply.cut == nil && tally.lines == 0 && state.performed > 0
            let implicit = !executor.reachesBehind && noLinesAfterSteps && tally.text > 0
            if implicit, replies?.finishIfEmpty() != false { return .done(nil) }
            // A change of plan gets a fresh look even on the last turn. Only the user
            // can extend the run this way, never a command from the planner.
            if replies?.pending == true {
                turn -= 1
                continue
            }
            // No text at all after earlier steps: retry once, then fail.
            if noLinesAfterSteps {
                guard !reasked else { throw AgentError.plannerStopped }
                state.remember("(your reply was empty: write done if the task is complete)")
                reasked = true
                turn -= 1
                continue
            }
            if let cut = reply.cut {
                // Steps already ran: the next look shows where things are.
                guard tally.performed > 0 || !reasked else { throw cut }
                state.remember("(your reply was cut off; carry on from the new picture)")
            } else if tally.commands == 0 {
                guard !reasked else { throw AgentError.nothingPlanned }
                state.remember("(your reply had no command Morse could run: write commands, one per line)")
            } else {
                if state.onlyTalks(tally), replies?.finishIfEmpty() != false { return .done(nil) }
                if tally.performed > 0 { reasked = false }
                continue
            }
            if tally.performed == 0 {
                reasked = true
                turn -= 1
            }
        }
        return .outOfTurns
    }

    /// The run's clock, steps and log as it goes.
    struct State {
        let run: AgentRun
        var session: (any PlannerSession)?
        let report: @Sendable (Event) -> Void
        let clock = ContinuousClock()
        let started: ContinuousClock.Instant
        let id = UUID()
        let date = Date()
        var navigation = NavigationHistory()
        var turn = 1
        var steps: [String] = []
        /// Commands that ran since the latest user message.
        var performed = 0
        var interruption = ResumeGuard()
        var memo = Memo()
        var typing = TypingHistory()
        /// A reply took longer than the planner's `patience`: the ones after it may take as long as they need.
        var waits = false
        var firstRequest = false
        var uncheckedWrite = false
        var expecting: Expectation?  // A held `done … when "words"` (`AgentRun+Expect`).
        /// The planner read calendar events or opened Gmail: the trace leaves its words out.
        var mailOrCalendarRead = false

        init(run: AgentRun, report: @escaping @Sendable (Event) -> Void) {
            self.run = run
            typing.request(run.said)
            self.report = report
            started = run.released ?? ContinuousClock.now
        }

        /// Runs one line.
        mutating func handle(_ line: PlannedLine, on observation: Sight, tally: inout ReplyTally)
            async throws
            -> Outcome
        {
            try Task.checkCancellation()
            if RunReplies.current?.pending == true { return .lookAgain }
            tally.lines += 1
            guard tally.lines <= AgentRun.mostLines else { throw AgentError.runaway }
            switch line {
            case .unreadable(let text, let error):
                record(.unreadable) { .unreadable(line: text, error, at: $0) }
                remember("(skipped an unreadable line: \(error.reason))")
                tally.doubt = tally.doubt ?? "a line before it couldn't be read"
                tally.strayed = true
                if AgentCommand.meant(text) { tally.stale = tally.stale ?? "a step before it couldn't be read" }
                return .next
            case .command(let command, let text):
                // Releasing a held button can commit a drop even if the destination changed.
                if case .drag = command, RunReplies.current?.pointerYielded == true {
                    guard RunReplies.current?.finishIfEmpty() != false else { return .lookAgain }
                    return .asked("I paused before dragging. Can you check the destination and ask again?", [])
                }
                if interruption.repeats(command) {
                    guard RunReplies.current?.finishIfEmpty() != false else { return .lookAgain }
                    return .asked("That could repeat an earlier step. What’s left to do?", [])
                }
                tally.commands += 1
                if let reason = tally.held(command) {
                    expect(command, line: text, on: observation)
                    let refusal = StepRefusal("held back: \(reason), so Morse looks again first")
                    record(.refused, verb: command.verb) { .refused(command, line: text, refusal, at: $0) }
                    remember(text + " (held back: \(reason); look at the new picture first)")
                    return .lookAgain
                }
                let step =
                    run.executor.isLive && tally.lines == 1 ? NavigationHistory.Step(command, on: observation) : nil
                if let step, navigation.repeats(step) {
                    if RunReplies.current?.finishIfEmpty() == false { return .lookAgain }
                    return .asked("I keep seeing the same screen before the same step. What should I try instead?", [])
                }
                // The executor speaks the answer. Settle the race with the composer
                // before speaking, while the session may still look busy.
                switch command {
                case .done, .ask:
                    if RunReplies.current?.finishIfEmpty() == false { return .lookAgain }
                default: break
                }
                if let question = typing.question(command, on: observation, turn: turn) {
                    if RunReplies.current?.finishIfEmpty() == false { return .lookAgain }
                    return .asked(question, [])
                }
                let edit = firstRequest && tally.lines == 1 ? singleEdit(command, on: observation) : .plan
                if case .clarify = edit {
                    guard RunReplies.current?.finishIfEmpty() != false else { return .lookAgain }
                    return .asked("Can you confirm the field and the text to enter?", [])
                }
                // Its words and the next picture's mail stay out of the trace.
                if case .open(.gmail) = command { mailOrCalendarRead = true }
                let starting = clock.now
                // The gate, when there is one, says how long it and its countdown held the step.
                let gate = GateClock()
                let verified: Bool
                do {
                    let (effect, readout) = try await run.reading(command, on: observation, tally: tally, gate: gate)
                    typing.ran(command, on: observation, turn: turn, effect: effect)
                    if !readout.isEmpty { mailOrCalendarRead = true }
                    // Measured before any timing is written, so a slow disk doesn't count.
                    let (took, finished) = (Self.ms(clock.now - starting - gate.held), at)
                    marks(gate, verb: command.verb, at: finished)
                    record(.command, verb: command.verb, took: took, at: finished) {
                        .ran(command, line: text, effect: effect, at: $0)
                    }
                    interruption.record(command)
                    verified = run.executor.isLive && run.executor.verifies(command, on: observation)
                    if verified { RunReplies.current?.verified(command) }
                    remember(PlannerPrompt.step(text, command, observation, run.executor) + readout)
                    if run.executor.isLive, case .open(let target) = command { await run.observer.follow(target) }
                } catch let refusal as StepRefusal {
                    if refusal.inputPosted {
                        interruption.record(command, uncertain: true)
                        RunReplies.current?.possibleInput()
                        if !refusal.selectionOnly {
                            stopAfterWrite(command, on: observation)
                        }
                    }
                    marks(gate, verb: command.verb)
                    typing.refused(command, on: observation, turn: turn, refusal: refusal)
                    record(.refused, verb: command.verb) { .refused(command, line: text, refusal, at: $0) }
                    remember(PlannerPrompt.step(text, refusal))
                    if refusal.inputPosted { tally.ran(command, live: true, on: observation) }
                    return .lookAgain
                } catch {
                    // Esc during the countdown: the gate's times still count.
                    marks(gate, verb: command.verb)
                    throw error
                }
                performed += 1
                tally.performed += 1
                tally.navigation = step
                tally.ran(command, by: run.executor, on: observation)
                if verified, case .check(let field, let value) = edit {
                    return try await completedEdit(field, text: value, on: observation)
                }
                if case .done(let summary) = command { return .finished(summary) }
                if case .ask(let question, let choices) = command { return .asked(question, choices) }
                return .next
            }
        }

        mutating func remember(_ step: String) { keep("turn \(turn): " + step) }
    }
}
