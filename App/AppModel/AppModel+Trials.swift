import Foundation
import MorseContext
import MorseCore
import MorsePipeline
import MorseSpeech

extension AppModel {
    /// Recording-time local speech trials. Launch flags only, both off by default.
    func startTrial(tapped: Bool) {
        let flags = ProcessInfo.processInfo.environment
        let long = flags["MORSE_LONG_PROMPTS"] == "1"
        let stop = tapped && flags["MORSE_STOP_PHRASE"] == "1"
        guard long || stop, let id = takes.recording, start == .dictationKey, !switched,
            !secureInput, !passwordField, let lookup = preparedContext, let speech = speechModels.engine
        else { return }
        let audio = audio
        let recorder = recorder
        let pipeline = pipeline(speech: speech)
        trialTask = Task { [weak self] in
            // A quick tap can precede the mic opening on the serial audio queue.
            await withCheckedContinuation { ready in
                audio.async { ready.resume() }
            }
            let context = await lookup.value.context
            guard let self, trialActive(id, speech: speech),
                var trial = PauseDictation(
                    take: id, start: start, tapped: tapped, secret: false, pipeline: pipeline, context: context,
                    longPrompts: long, stopPhrase: stop)
            else { return }
            while trialActive(id, speech: speech) {
                guard let samples = recorder.prefix(maxSeconds: PauseDictation.maxSeconds) else {
                    return discardTrial()
                }
                // Nonisolated and sequential. Only publish a completed observation.
                await trial.observe(samples)
                guard trialActive(id, speech: speech) else { return }
                paused = trial
                if stop, case .handsFree = trigger.state,
                    let fresh = recorder.prefix(maxSeconds: PauseDictation.maxSeconds),
                    trial.shouldStop(fresh, take: id, start: start, secret: false, pipeline: pipeline)
                {
                    return handle(.ended, endedByVoice: true)
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func trialActive(_ id: Int, speech: any SpeechToText) -> Bool {
        guard !Task.isCancelled, takes.recording == id else { return false }
        secureInput = secureInput || SecureInput.isSecret(front: frontApp)
        guard !secureInput, !passwordField, !switched, let current = speechModels.engine,
            current as AnyObject === speech as AnyObject
        else {
            discardTrial()
            return false
        }
        return true
    }

    func discardTrial() {
        trialTask?.cancel()
        trialTask = nil
        paused = nil
    }
}
