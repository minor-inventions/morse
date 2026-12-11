import MorseContext
import MorseCore
import MorseInsert
import MorsePipeline
import MorseSpeech

extension AppModel {
    /// A dead mic can leave hands-free listening stuck on its last loud chunk.
    /// Watch only this recording. Its release or Esc ends the watch too.
    func watchForMicStall(take: Int) async {
        while takes.recording == take, phase == .listening, !Task.isCancelled {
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
    func recoverInterrupted(_ samples: [Float], job: ReleasedTake) async {
        guard isCurrent(job) else { return }
        guard !job.isSecret(),
            let speech = speechModels.engine, let engine = speechModels.active?.engine,
            engine == .parakeet || engine == .cohere
        else { return showResult(problem: .micInterrupted(copied: false)) }

        let local = pipeline(speech: speech)
        var prepared = PreparedContext(Context(frontApp: job.front))
        if let lookup = job.lookup, let ready = await Context.ready(lookup, within: Self.longestContextWait) {
            prepared = ready
        }
        await waitForClipboard()
        let notice = await local.recoverInterrupted(
            samples, prepared: prepared, edges: job.edges,
            mayCopy: {
                self.isCurrent(job) && !job.isSecret() && !SecureInput.isSecret(front: FrontApp.current())
            },
            copy: { Inserter.copy($0) })
        guard isCurrent(job) else { return }
        showResult(problem: notice)
    }
}
