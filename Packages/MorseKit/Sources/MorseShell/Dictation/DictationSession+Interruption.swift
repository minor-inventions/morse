import MorseContext
import MorseCore
import MorseDictation
import MorseMacPaste
import MorseSpeech

extension DictationSession {
    /// A dead mic can leave hands-free listening stuck on its last loud chunk.
    /// Watch only this recording. Its release or Esc ends the watch too.
    func watchForMicStall(take: Int) async {
        while takes.recording == take, !Task.isCancelled {
            guard host?.phase == .listening else { return cancel() }
            if recorder.isStalled {
                host?.resetDictationKeys()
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
        guard job.practice == nil, !job.privacy.refresh(field: false),
            let speech = speechModels.engine, let engine = speechModels.active?.engine,
            engine == .transcribeCpp || engine == .parakeet || engine == .cohere || engine == .tinyASR
        else { return showResult(problem: .micInterrupted(copied: false)) }

        let local = pipeline(speech: speech)
        var prepared = PreparedContext(Context(frontApp: job.front))
        if let lookup = job.lookup, let ready = await Context.ready(lookup, within: Self.longestContextWait) {
            prepared = ready
        }
        let notice = await local.recoverInterrupted(
            samples, prepared: prepared,
            mayCopy: {
                self.isCurrent(job) && !job.privacy.refresh()
            },
            copy: { Inserter.copy($0) })
        guard isCurrent(job) else { return }
        showResult(problem: notice)
    }
}
