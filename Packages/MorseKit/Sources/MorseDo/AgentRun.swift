import Foundation
import MorseModels

/// One request carried out: look, ask the planner, and run each command line the moment it
/// is complete, while the planner writes the next; then look again, until a `done` or the
/// turns run out.
public struct AgentRun: Sendable {
    public let task: String
    public let planner: any Planner
    public let observer: any Observer
    public let executor: any CommandExecutor
    /// Planning turns at most, each with a fresh look.
    public let turns: Int
    public let log: StepLog?
    /// Recent steps the planner is reminded of.
    static let remembered = 20
    /// Lines one reply may hold before the run stops it: a turn is a handful of commands,
    /// and a reply that repeats itself would otherwise go on costing (and, live, typing).
    public static let mostLines = 40
    /// The same for a reply's text, which could otherwise run on without ever ending a line.
    public static let mostText = 16_000

    public init(
        task: String, planner: any Planner, observer: any Observer, executor: any CommandExecutor, turns: Int = 1,
        log: StepLog? = nil
    ) {
        self.task = task
        self.planner = planner
        self.observer = observer
        self.executor = executor
        self.turns = max(1, turns)
        self.log = log
    }

    /// What happened, as it happens. `at` and `took` are milliseconds, `at` after the run started.
    public enum Event: Sendable {
        case observed(Observation, turn: Int, at: Int, took: Int)
        case requested(turn: Int, at: Int)
        case firstText(turn: Int, at: Int)
        case ran(AgentCommand, line: String, effect: String, at: Int)
        case refused(AgentCommand, line: String, StepRefusal, at: Int)
        case unreadable(line: String, LineError, at: Int)
        case replyEnded(turn: Int, at: Int)
    }

    public enum Ending: Sendable, Equatable {
        /// The planner wrote `done`.
        case done(String?)
        /// Every turn was used without a `done`.
        case outOfTurns
    }

    public func run(_ report: @escaping @Sendable (Event) -> Void) async throws -> Ending {
        var state = State(run: self, report: report)
        for turn in 1...turns {
            try Task.checkCancellation()
            state.turn = turn
            let looking = state.clock.now
            let observation = try await observer.observe()
            try Task.checkCancellation()
            let took = State.ms(state.clock.now - looking)
            state.record(.observe, took: took) { .observed(observation, turn: turn, at: $0, took: took) }
            let executor = self.executor
            Task { await executor.prepare(observation) }
            let request = PlannerTurn(
                instructions: PlannerPrompt.instructions,
                text: PlannerPrompt.turn(
                    task: task, observation: observation, steps: state.steps, reachesBehind: executor.reachesBehind),
                frame: observation.frame)
            state.record(.request) { .requested(turn: turn, at: $0) }
            var lines = CommandStream()
            var started = false
            var tally = Tally()
            var outcome = Outcome.next
            reading: for try await text in planner.plan(request) {
                tally.text += text.utf8.count
                // Leaving the reply's loop ends its stream, which cancels the request.
                guard tally.text <= AgentRun.mostText else { throw AgentError.runaway }
                if !started {
                    started = true
                    state.record(.firstToken) { .firstText(turn: turn, at: $0) }
                }
                for line in lines.feed(text) {
                    outcome = try await state.handle(line, on: observation, tally: &tally)
                    if outcome != .next { break reading }
                }
            }
            // The planner said its reply is complete: a last line without a newline counts.
            if outcome == .next {
                for line in lines.finish() {
                    outcome = try await state.handle(line, on: observation, tally: &tally)
                    if outcome != .next { break }
                }
            }
            if case .finished(let summary) = outcome { return .done(summary) }
            state.record(.reply) { .replyEnded(turn: turn, at: $0) }
            // After steps that ran, an empty reply means there's nothing left to do.
            if tally.lines == 0, state.performed > 0 { return .done(nil) }
            guard tally.commands > 0 else { throw AgentError.nothingPlanned }
        }
        return .outOfTurns
    }

    /// What a line leaves the run to do.
    private enum Outcome: Equatable {
        /// Read the reply's next line.
        case next
        /// `done`: the task is complete.
        case finished(String?)
        /// A refused step, or a `done` the run doesn't believe yet: stop reading the reply and
        /// look again.
        case lookAgain
    }

    /// One reply's lines so far.
    private struct Tally {
        var lines = 0
        var commands = 0
        /// UTF-8 bytes received.
        var text = 0
        /// Why a `done` in this reply can't be believed without a look: a line before it
        /// couldn't be read, or a wait came before it (so the planner meant to see the result).
        var doubt: String?
        /// A live `open` ran: the screen and the app in front changed, so pixels, `#N` and keys
        /// planned from the old picture would land somewhere else.
        var opened = false
    }

    /// The run's clock, steps and log as it goes.
    private struct State {
        let run: AgentRun
        let report: @Sendable (Event) -> Void
        let clock = ContinuousClock()
        let started: ContinuousClock.Instant
        let id = UUID()
        let date = Date()
        var turn = 1
        var steps: [String] = []
        /// Commands that ran.
        var performed = 0

        init(run: AgentRun, report: @escaping @Sendable (Event) -> Void) {
            self.run = run
            self.report = report
            started = ContinuousClock.now
        }

        var at: Int { Self.ms(clock.now - started) }

        static func ms(_ duration: Duration) -> Int {
            Int((duration / .milliseconds(1)).rounded())
        }

        /// Reports the event and keeps its timing, both stamped with the same moment.
        func record(_ step: StepTiming.Step, verb: String? = nil, took: Int? = nil, _ event: (Int) -> Event) {
            let at = self.at
            report(event(at))
            let timing = StepTiming(
                run: id, date: date, provider: run.planner.provider, model: run.planner.model,
                live: run.executor.isLive, turn: turn, step: step, verb: verb, at: at, took: took)
            // Timings never stop a run.
            try? run.log?.add(timing)
        }

        /// Runs one line.
        mutating func handle(_ line: PlannedLine, on observation: Observation, tally: inout Tally) async throws
            -> Outcome
        {
            try Task.checkCancellation()
            tally.lines += 1
            guard tally.lines <= AgentRun.mostLines else { throw AgentError.runaway }
            switch line {
            case .unreadable(let text, let error):
                record(.unreadable) { .unreadable(line: text, error, at: $0) }
                remember("(skipped an unreadable line: \(error.reason))")
                tally.doubt = tally.doubt ?? "a line before it couldn't be read"
                return .next
            case .command(let command, let text):
                tally.commands += 1
                if tally.opened, command.acts {
                    let refusal = StepRefusal("the screen changed after open, so Morse looks again first")
                    record(.refused, verb: command.verb) { .refused(command, line: text, refusal, at: $0) }
                    remember(text + " (held back: it was planned before open changed the screen)")
                    return .lookAgain
                }
                if case .done = command, let doubt = tally.doubt {
                    let refusal = StepRefusal("not finished yet: \(doubt), so Morse looks again first")
                    record(.refused, verb: command.verb) { .refused(command, line: text, refusal, at: $0) }
                    remember(text + " (held back: \(doubt); look at the new picture before writing done)")
                    return .lookAgain
                }
                let starting = clock.now
                do {
                    let effect = try await run.executor.perform(command, on: observation)
                    let took = Self.ms(clock.now - starting)
                    record(.command, verb: command.verb, took: took) {
                        .ran(command, line: text, effect: effect, at: $0)
                    }
                    remember(run.executor.isLive ? text : text + " (dry run: not performed)")
                    if run.executor.isLive, case .open(let target) = command {
                        tally.opened = true
                        await run.observer.follow(target)
                    }
                } catch let refusal as StepRefusal {
                    record(.refused, verb: command.verb) { .refused(command, line: text, refusal, at: $0) }
                    remember(text + " (refused: \(refusal.reason))")
                    // The lines after it may count on it (a focus, then typing): look again.
                    return .lookAgain
                }
                performed += 1
                switch command {
                case .done(let summary): return .finished(summary)
                case .wait: tally.doubt = tally.doubt ?? "it came after a wait"
                default: break
                }
                return .next
            }
        }

        mutating func remember(_ step: String) {
            steps.append("turn \(turn): " + step)
            if steps.count > AgentRun.remembered { steps.removeFirst(steps.count - AgentRun.remembered) }
        }
    }
}
