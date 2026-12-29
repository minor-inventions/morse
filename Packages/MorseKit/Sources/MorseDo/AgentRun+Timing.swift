import Foundation

extension AgentRun.State {
    var at: Int { Self.ms(clock.now - started) }

    static func ms(_ duration: Duration) -> Int {
        Int((duration / .milliseconds(1)).rounded())
    }

    /// Reports the event and keeps its timing, both stamped with the same moment: `at`, or now.
    func record(
        _ step: StepTiming.Step, verb: String? = nil, took: Int? = nil, at: Int? = nil, _ event: (Int) -> AgentRun.Event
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

    /// Keeps a timing that has no event of its own.
    func mark(_ step: StepTiming.Step, verb: String? = nil, took: Int? = nil, at: Int? = nil) {
        let timing = StepTiming(
            run: id, date: date, provider: run.planner?.provider ?? "Mac", model: run.planner?.model ?? "",
            live: run.executor.isLive, turn: turn, step: step, verb: verb, at: at ?? self.at, took: took)
        // Timings never stop a run.
        try? run.log?.add(timing)
    }
}
