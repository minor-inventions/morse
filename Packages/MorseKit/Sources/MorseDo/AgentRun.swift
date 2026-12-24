import Foundation
import MorseModels
import MorseSearch
import Synchronization

/// One request carried out: look, ask the planner, and run each command line the moment it
/// is complete, while the planner writes the next; then look again, until a `done` or the
/// turns run out.
public struct AgentRun: Sendable {
    public let task: String
    public let planner: any Planner
    public let observer: any Observer
    public let executor: any CommandExecutor
    /// Planning turns, each with a fresh look. A turn interrupted by the user is replaced.
    public let turns: Int
    public let log: StepLog?
    /// When the key went up, if the run came from one: timings count from it.
    public let released: ContinuousClock.Instant?
    /// `just live-do`'s record of each step in words; nil everywhere else.
    public let trace: LiveTrace?
    /// A request `QuickCommand` reads ("open gmail") is opened at once, with no look or planner.
    public let quick: Bool
    let richAnswer: Bool
    /// Read when a model is asked, not when the run starts: the list may still be on its way.
    public typealias Apps = @Sendable () async -> [String]
    let apps: Apps
    private let appSearch: AppSearch?
    public typealias ShowFiles = @MainActor @Sendable (FileRequest) -> Void
    private let showFiles: ShowFiles?
    static let remembered = 20
    /// Lines one reply may hold before the run stops it: a turn is a handful of commands,
    /// and a reply that repeats itself would otherwise go on costing (and, live, typing).
    public static let mostLines = 40
    public static let mostText = 16_000

    public init(
        task: String, planner: any Planner, observer: any Observer, executor: any CommandExecutor, turns: Int = 1,
        log: StepLog? = nil, released: ContinuousClock.Instant? = nil, trace: LiveTrace? = nil, quick: Bool = true,
        appSearch: AppSearch? = nil, richAnswer: Bool = false, apps: @escaping Apps = { [] },
        showFiles: ShowFiles? = nil
    ) {
        self.apps = apps
        self.richAnswer = richAnswer
        self.task = task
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
        do { result = .success(try await run(&state)) } catch { result = .failure(error) }
        RunReplies.current?.close()
        await state.session?.close()
        state.mark(.ended)
        return try result.get()
    }

    private func run(_ state: inout State) async throws -> Ending {
        let replies = RunReplies.current
        if released != nil { state.mark(.transcribed) }
        // Only a direct request can reach the index. Never include a result or a correction
        // to a local lookup in the planner conversation.
        if quick, let showFiles, let request = FileRequest.parse(task) {
            try await observer.check()
            try Task.checkCancellation()
            guard replies?.finishIfEmpty() != false else { return .done("Please try the file search again.") }
            // A bare “open PDF Expert” can name an installed app. Never guess by similarity here.
            if let appSearch, case .direct(.app(let name)) = QuickCommand.parse(task),
                request.text.caseInsensitiveCompare(name) == .orderedSame,
                await appSearch.workspace.application(named: name) != nil
            {
                try await observer.check()
                try Task.checkCancellation()
                if try await state.open(.app(name)) { return .done(nil) }
            }
            try Task.checkCancellation()
            await showFiles(request)
            return .done(nil)
        }
        if quick, let undone = try await calendarUndo() { return .done(undone) }
        if quick, let command = QuickCommand.parse(task),
            let ending = try await state.open(command, using: appSearch)
        {
            return ending
        }
        // Retry an unusable reply once without charging a turn.
        var reasked = false
        var turn = 0
        var corrections: [String] = []
        // What the last look saw, when steps ran on it since: the next look waits for the screen.
        var acted: Sight?
        var lookedUp = quick ? calendarLookup() : nil  // A calendar question is looked up before the first call.
        // If a reply races the last turn, either take it or tell the composer it was too late.
        while turn < turns || replies?.finishIfEmpty() == false {
            try Task.checkCancellation()
            turn += 1
            state.turn = turn
            if let acted {
                let settling = state.clock.now
                await observer.settle(after: acted)
                // Esc while it settled: no look after a stop.
                try Task.checkCancellation()
                state.mark(.settle, took: State.ms(state.clock.now - settling))
            }
            let looking = state.clock.now
            let observation = try await observer.observe()
            try Task.checkCancellation()
            let took = State.ms(state.clock.now - looking)
            state.record(.observe, took: took) { [turn] in .observed(observation, turn: turn, at: $0, took: took) }
            let executor = self.executor
            Task { await executor.prepare(observation) }
            if let changes = replies?.take(), !changes.isEmpty {
                corrections += changes
                // An earlier step alone cannot satisfy a later request.
                state.performed = 0
            }
            let request = try await state.request(observation, corrections: corrections, lookingUp: &lookedUp)
            let reply = try await read(request, on: observation, state: &state)
            acted = reply.tally.settleTarget(observation)
            if case .finished(let summary) = reply.outcome { return .done(summary) }
            if case .asked(let question, let choices) = reply.outcome { return .asked(question, choices: choices) }
            // A correction or refusal abandons the stream. Never reuse its tail on a fresh look.
            if reply.outcome == .lookAgain, let planner = planner as? any SessionPlanner {
                await state.session?.close()
                state.session = planner.openSession()
            }
            state.record(.reply) { [turn] in .replyEnded(turn: turn, at: $0) }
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
                continue
            }
            if tally.performed == 0 {
                reasked = true
                turn -= 1
            }
        }
        return .outOfTurns
    }

    /// Run each whole line as it arrives. Never run the partial last line of a cut reply.
    private func read(_ request: PlannerTurn, on observation: Sight, state: inout State) async throws -> Reply {
        let turn = state.turn
        state.record(.request) { .requested(turn: turn, at: $0) }
        var lines = CommandStream(richAnswer: richAnswer)
        var started = false
        var lined = false
        var tally = ReplyTally()
        var outcome = Outcome.next
        // The provider's cache counts arrive with the reply (OpenAI's only once it completes).
        let counts = CacheCounts()
        var request = request
        request.cache = { counts.set($0) }
        defer { if let got = counts.get() { state.markTokens(got) } }
        // Only the reply's own errors can be a cut-off: a step's error always ends the run.
        let source = state.session?.plan(request) ?? planner.plan(request)
        let replies = RunReplies.current
        var reply = (replies?.listen(source) ?? source).makeAsyncIterator()
        defer { replies?.stopListening() }
        reading: while true {
            let next: String?
            do { next = try await reply.next() } catch let error where state.session == nil && Self.cutOff(error) {
                return Reply(outcome: outcome, tally: tally, cut: error)
            }
            try Task.checkCancellation()
            if replies?.pending == true { return Reply(outcome: .lookAgain, tally: tally) }
            guard let text = next else { break }
            tally.text += text.utf8.count
            // Leaving the reply's loop ends its stream, which cancels the request.
            guard tally.text <= AgentRun.mostText else { throw AgentError.runaway }
            if !started {
                started = true
                state.record(.firstToken) { .firstText(turn: turn, at: $0) }
            }
            for line in lines.feed(text) {
                if !lined {
                    lined = true
                    state.mark(.firstLine)
                }
                outcome = try await state.handle(line, on: observation, tally: &tally)
                if outcome != .next { break reading }
            }
        }
        // The planner said its reply is complete: a last line without a newline counts.
        if outcome == .next {
            for line in lines.finish() {
                if !lined {
                    lined = true
                    state.mark(.firstLine)
                }
                outcome = try await state.handle(line, on: observation, tally: &tally)
                if outcome != .next { break }
            }
        }
        return Reply(outcome: outcome, tally: tally, cut: nil)
    }

    /// Only stateless planners can retry a broken stream.
    static func cutOff(_ error: any Error) -> Bool {
        switch error {
        // A connection lost mid-reply arrives as offline (`AssistantError(URLError)`).
        case AssistantError.cutOff, AssistantError.unreachable, AssistantError.offline: return true
        case AssistantError.server(let status): return status >= 500
        default: return false
        }
    }

    private struct Reply {
        var outcome: Outcome
        var tally: ReplyTally
        var cut: (any Error)?
    }

    /// What a line leaves the run to do.
    enum Outcome: Equatable {
        /// Read the reply's next line.
        case next
        /// `done`: the task is complete.
        case finished(String?)
        /// `ask`: the run waits on the user's answer, which comes as the next request.
        case asked(String, [String])
        /// A refused step, or a `done` the run doesn't believe yet: stop reading the reply and
        /// look again.
        case lookAgain
    }

    /// The run's clock, steps and log as it goes.
    struct State {
        let run: AgentRun
        fileprivate var session: (any PlannerSession)?
        let report: @Sendable (Event) -> Void
        let clock = ContinuousClock()
        let started: ContinuousClock.Instant
        let id = UUID()
        let date = Date()
        var turn = 1
        var steps: [String] = []
        /// Commands that ran since the latest user message.
        var performed = 0
        /// The planner read calendar events or opened Gmail: the trace leaves its words out.
        var mailOrCalendarRead = false

        init(run: AgentRun, report: @escaping @Sendable (Event) -> Void) {
            self.run = run
            session = (run.planner as? any SessionPlanner)?.openSession()
            self.report = report
            started = run.released ?? ContinuousClock.now
        }

        var at: Int { Self.ms(clock.now - started) }

        static func ms(_ duration: Duration) -> Int {
            Int((duration / .milliseconds(1)).rounded())
        }

        /// Reports the event and keeps its timing, both stamped with the same moment: `at`, or now.
        func record(
            _ step: StepTiming.Step, verb: String? = nil, took: Int? = nil, at: Int? = nil, _ event: (Int) -> Event
        ) {
            let at = at ?? self.at
            let happened = event(at)
            report(happened)
            run.trace?.add(happened, mailOrCalendarRead: mailOrCalendarRead)
            mark(step, verb: verb, took: took, at: at)
        }

        /// The gate's check and countdown for a step, when it had them.
        /// Stamped `at` the step's end when it ran, so they never read later than the step.
        func marks(_ gate: GateClock, verb: String, at: Int? = nil) {
            let (check, countdown) = gate.times
            if let check { mark(.gate, verb: verb, took: Self.ms(check), at: at) }
            if let countdown { mark(.countdown, verb: verb, took: Self.ms(countdown), at: at) }
        }

        func markTokens(_ counts: TokenCounts) {
            let timing = StepTiming(
                run: id, date: date, provider: run.planner.provider, model: run.planner.model,
                live: run.executor.isLive, turn: turn, step: .tokens, at: at, prompt: counts.prompt,
                cached: counts.cached, output: counts.output, thinking: counts.thinking)
            try? run.log?.add(timing)
        }

        /// Keeps a timing that has no event of its own.
        func mark(_ step: StepTiming.Step, verb: String? = nil, took: Int? = nil, at: Int? = nil) {
            let timing = StepTiming(
                run: id, date: date, provider: run.planner.provider, model: run.planner.model,
                live: run.executor.isLive, turn: turn, step: step, verb: verb, at: at ?? self.at, took: took)
            // Timings never stop a run.
            try? run.log?.add(timing)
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
                if AgentCommand.meant(text) { tally.stale = tally.stale ?? "a step before it couldn't be read" }
                return .next
            case .command(let command, let text):
                tally.commands += 1
                if let reason = tally.held(command) {
                    let refusal = StepRefusal("held back: \(reason), so Morse looks again first")
                    record(.refused, verb: command.verb) { .refused(command, line: text, refusal, at: $0) }
                    remember(text + " (held back: \(reason); look at the new picture first)")
                    return .lookAgain
                }
                // The executor speaks the answer. Settle the race with the composer
                // before speaking, while the session may still look busy.
                switch command {
                case .done, .ask:
                    if RunReplies.current?.finishIfEmpty() == false { return .lookAgain }
                default: break
                }
                // Its words and the next picture's mail stay out of the trace.
                if case .open(.gmail) = command { mailOrCalendarRead = true }
                let starting = clock.now
                // The gate, when there is one, says how long it and its countdown held the step.
                let gate = GateClock()
                do {
                    let (effect, readout) = try await run.reading(command, on: observation, tally: tally, gate: gate)
                    if !readout.isEmpty { mailOrCalendarRead = true }
                    // Measured before any timing is written, so a slow disk doesn't count.
                    let (took, finished) = (Self.ms(clock.now - starting - gate.held), at)
                    marks(gate, verb: command.verb, at: finished)
                    record(.command, verb: command.verb, took: took, at: finished) {
                        .ran(command, line: text, effect: effect, at: $0)
                    }
                    remember(PlannerPrompt.step(text, command, observation, run.executor) + readout)
                    if run.executor.isLive, case .open(let target) = command { await run.observer.follow(target) }
                } catch let refusal as StepRefusal {
                    marks(gate, verb: command.verb)
                    record(.refused, verb: command.verb) { .refused(command, line: text, refusal, at: $0) }
                    remember(text + " (refused: \(refusal.reason))")
                    if refusal.inputPosted { tally.ran(command, live: true, on: observation) }
                    return .lookAgain
                } catch {
                    // Esc during the countdown: the gate's times still count.
                    marks(gate, verb: command.verb)
                    throw error
                }
                performed += 1
                tally.performed += 1
                tally.ran(command, by: run.executor, on: observation)
                if case .done(let summary) = command { return .finished(summary) }
                if case .ask(let question, let choices) = command { return .asked(question, choices) }
                return .next
            }
        }

        mutating func remember(_ step: String) {
            steps.append("turn \(turn): " + step)
            if steps.count > AgentRun.remembered { steps.removeFirst(steps.count - AgentRun.remembered) }
        }
    }
}

/// One reply's token counts, set from the stream's task and read when the reply ends.
private final class CacheCounts: Sendable {
    private let value = Mutex<TokenCounts?>(nil)
    /// A later event can add what the model wrote to the prompt's counts (Anthropic's do).
    func set(_ counts: TokenCounts) {
        value.withLock { kept in
            guard var merged = kept else { return kept = counts }
            if counts.prompt > 0 { (merged.prompt, merged.cached) = (counts.prompt, counts.cached) }
            merged.output = counts.output ?? merged.output
            merged.thinking = counts.thinking ?? merged.thinking
            kept = merged
        }
    }
    func get() -> TokenCounts? { value.withLock { $0 } }
}
