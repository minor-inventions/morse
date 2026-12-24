import MorseModels
import Synchronization

extension AgentRun.State {
    /// Keeps the provider's token counts for this turn's request. Counts only.
    func markCache(_ counts: PromptCache) {
        let timing = StepTiming(
            run: id, date: date, provider: run.planner.provider, model: run.planner.model,
            live: run.executor.isLive, turn: turn, step: .cache, at: at, prompt: counts.prompt,
            cached: counts.cached)
        try? run.log?.add(timing)
    }
}

/// One reply's prompt-cache counts, set from the stream's task and read when the reply ends.
final class CacheCounts: Sendable {
    private let value = Mutex<PromptCache?>(nil)

    /// The request, set to tell the counts it gets.
    static func attach(to request: PlannerTurn) -> (PlannerTurn, CacheCounts) {
        let counts = CacheCounts()
        var request = request
        request.cache = { counts.set($0) }
        return (request, counts)
    }

    func set(_ counts: PromptCache) { value.withLock { $0 = counts } }
    func get() -> PromptCache? { value.withLock { $0 } }
}
