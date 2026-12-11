import MorseContext
import MorseCore
import MorseInsert
import MorsePipeline
import MorseSpeech

extension AppModel {
    /// A dead mic can leave hands-free listening stuck on its last loud chunk.
    /// Watch only this recording. Its release or Esc ends the watch too.
    func watchForMicStall(take: Int) async {
        while self.take == take, phase == .listening, !Task.isCancelled {
            if !start.asks, recorder.isStalled {
                trigger.reset()
                timer?.cancel()
                keyMonitor.catchEscape(false)
                // Even if a chunk arrives while stop drains the tail, we ended
                // the take ourselves, so it can never go to automatic paste.
                return finish(trimQuiet: true, stalled: true)
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// The partial text goes only to the transient, Mac-only clipboard. No
    /// cleanup provider, assistant, automatic paste, history or transcript log.
    func recoverInterrupted(_ samples: [Float], take: Int, edges: SpokenEdges?) async {
        guard self.take == take, phase == .working else { return }
        dropSpeculation()
        turn = nil
        let lookup = preparedContext
        preparedContext = nil
        guard !secureInput, !passwordField, !SecureInput.isSecret(front: frontApp),
            let speech = speechModels.engine, let engine = speechModels.active?.engine,
            engine == .parakeet || engine == .cohere
        else { return fail(.micInterrupted(copied: false)) }

        let local = Pipeline(speech: speech, starter: .starter, words: WordSources.user())
        var prepared = PreparedContext(Context(place: place))
        if let lookup, let ready = await Context.ready(lookup, within: Self.longestContextWait) {
            prepared = ready
        }
        let notice = await local.recoverInterrupted(
            samples, prepared: prepared, edges: edges,
            mayCopy: {
                self.take == take && phase == .working && !SecureInput.isSecret(front: frontApp)
                    && !SecureInput.isSecret(front: FrontApp.current())
            },
            copy: { Inserter.copy($0) })
        guard self.take == take, phase == .working, !Task.isCancelled else { return }
        fail(notice)
    }
}
