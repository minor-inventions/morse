import Foundation
import MorseAudio
import MorseTurnTaking

/// The end of a hands-free question (the assistant's key tapped): it ends on a 2 s pause, or
/// on the key, the pill or Esc.
extension AppModel {
    /// Every 100 ms while a question listens hands-free (the assistant's key tapped): how
    /// loud the last slice was, for `DictationEnd`.
    func watchEnding() {
        ending?.cancel()
        dictationEnd = DictationEnd(started: ProcessInfo.processInfo.systemUptime)
        let recorder = recorder
        ending = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled, phase == .listening, var end = dictationEnd else { return }
                let action = end.heard(
                    loudness: recorder.loudness(lastSeconds: 0.1), at: ProcessInfo.processInfo.systemUptime)
                dictationEnd = end
                if action == .finish { return endOnPause() }
            }
        }
    }

    /// No more listening for the end of this take: the key ends it.
    func stopWatchingEnding() {
        ending?.cancel()
        ending = nil
        dictationEnd = nil
    }

    /// The question is over: a long pause.
    private func endOnPause() {
        guard phase == .listening, dictationEnd != nil else { return }
        handle(.ended)
    }

    /// The dictation's recording is over, however it ended: stop watching for its end, and
    /// let go of a switched take's original key if its feature was turned off meanwhile.
    func dictationEnded() {
        stopWatchingEnding()
        if taking == .ask, !start.asks, !assistant.isOn { useAskKeys() }
        if taking == .dictate, start.asks, !dictationEnabled { useDictationKeys() }
    }
}
