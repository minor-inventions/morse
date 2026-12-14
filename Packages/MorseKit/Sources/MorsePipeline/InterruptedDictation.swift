import MorseCore

extension Pipeline {
    /// An incomplete command must never run. Keep the normal silence gate,
    /// spelling and rules, but bypass cleanup and expose only a local copy.
    @MainActor
    public func recoverInterrupted(
        _ samples: [Float], prepared: PreparedContext, edges: SpokenEdges? = nil,
        mayCopy: () -> Bool, copy: (String) -> Void
    ) async -> Problem {
        // Check again on the main actor immediately before the clipboard write.
        // Secure input can change or the take can be cancelled while we wait.
        guard !Task.isCancelled, mayCopy(),
            let result = try? await run(samples, prepared: prepared, mode: .dictate, edges: edges),
            case .paste(let text) = result.outcome, !text.allSatisfy(\.isWhitespace),
            !Task.isCancelled, mayCopy()
        else { return .micInterrupted(copied: false) }
        copy(text)
        return .micInterrupted(copied: true)
    }
}
