import MorseModels
import Synchronization

extension AgentRun.State {
    /// Keeps the provider's token counts for this turn's request. Counts only.
    func markTokens(_ counts: TokenCounts) {
        guard let planner = run.planner else { return }
        let timing = StepTiming(
            run: id, date: date, provider: planner.provider, model: planner.model,
            live: run.executor.isLive, turn: turn, step: .tokens, at: at, prompt: counts.prompt,
            cached: counts.cached, output: counts.output, thinking: counts.thinking)
        try? run.log?.add(timing)
    }
}

/// One reply's token counts, set from the stream's task and read when the reply ends.
final class CacheCounts: Sendable {
    private let value = Mutex<TokenCounts?>(nil)

    /// The request, set to tell the counts it gets.
    static func attach(to request: PlannerTurn) -> (PlannerTurn, CacheCounts) {
        let counts = CacheCounts()
        var request = request
        request.cache = { counts.set($0) }
        return (request, counts)
    }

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
