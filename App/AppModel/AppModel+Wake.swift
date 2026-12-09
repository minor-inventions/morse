import AVFoundation
import Foundation
import MorseAudio
import MorseCore
import MorseWake

/// The wake word (docs/adr/0018-wake-word.md, docs/adr/0020-wake-word-in-the-app.md):
/// say it and dictation starts as if the key were tapped; it ends on a 2 s pause, on
/// "done" and a short pause, or on the key, the pill or Esc as hands-free always has.
extension AppModel {
    /// Preferences key for the setting.
    static let wakeKey = "wakeWord"
    /// Preferences key for the test switch that shows the setting, until Savi's voice test
    /// passes (fewer than 1 in 10 missed, fewer than one false wake a day):
    /// `defaults write fyi.savi.morse wakeWordTesting -bool YES`, then relaunch.
    static let wakeTestingKey = "wakeWordTesting"

    /// Starts or stops listening to match the setting. `asking`: the user just turned it
    /// on, so macOS may ask for the mic. Never asked at launch.
    func useWakeWord(asking: Bool) {
        let wanted = wakeWord && wakeTesting && !AppDefaults.snapshotting && speechModels.engine != nil
        guard wanted else { return stopWakeWord() }
        // A key dictation has its own mic: start after it, not alongside (`dictationEnded`).
        guard wakeListener != nil || phase != .listening else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined where asking:
            Task { [weak self] in
                guard await AVCaptureDevice.requestAccess(for: .audio) else { return }
                self?.useWakeWord(asking: false)
            }
            return
        default:
            return
        }
        if wakeListener == nil {
            do {
                let model = WakeModel.bundled
                wakeListener = WakeListener(
                    detector: try LiveKitDetector(model), threshold: model.threshold,
                    onWake: { [weak self] wake in Task { @MainActor in self?.heard(wake) } })
            } catch {
                log.error("wake word model didn't load: \(error.localizedDescription, privacy: .public)")
                return
            }
        }
        let listener = wakeListener
        audio.async { [weak self] in
            do {
                try listener?.start()
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in self?.fail(.micWontStart, detail: message) }
            }
        }
    }

    func stopWakeWord() {
        guard let listener = wakeListener else { return }
        wakeListener = nil
        audio.async { listener.stop() }
    }

    /// The phrase was heard: start a dictation the way a tap of the key does.
    func heard(_ wake: Wake) {
        if phase == .looking || phase == .answering {
            stopAnswer()
            wakeListener?.resume()
            return
        }
        guard phase == .idle || phase == .problem, !trigger.isListening else {
            wakeListener?.resume()
            return
        }
        pendingWake = wake
        handle(.wake)
        if phase != .listening {
            pendingWake = nil
            wakeListener?.resume()
        }
    }

    /// For `listen()`: where the recording comes from when the wake word's listener has
    /// the mic. After a wake, a moment before it, so words said straight after the phrase
    /// are kept; after the key, from now. Nil when the listener isn't on.
    func wakeSource() -> (any AudioSource)? {
        woke = pendingWake
        pendingWake = nil
        endedOnDone = false
        guard let listener = wakeListener, listener.isListening else { return nil }
        guard let woke else { return listener.handOff(from: mach_absolute_time()) }
        let back = UInt64(AVAudioTime.hostTime(forSeconds: WakeListener.preRoll))
        watchEnding(background: woke.background)
        return listener.handOff(from: woke.at > back ? woke.at - back : 0)
    }

    /// What this dictation cuts off its own text.
    var spokenEdges: SpokenEdges? {
        guard woke != nil else { return nil }
        return SpokenEdges(phrase: WakeModel.bundled.phrase, endWord: endedOnDone ? SpokenEdges.done : nil)
    }

    /// Every 100 ms while a woken dictation listens: how loud the last slice was, for
    /// `DictationEnd`. In a short pause after a short burst, the burst is transcribed on
    /// this Mac to hear whether it was "done".
    private func watchEnding(background: Float) {
        ending?.cancel()
        dictationEnd = DictationEnd(started: ProcessInfo.processInfo.systemUptime, background: background)
        let recorder = recorder
        ending = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled, phase == .listening, var end = dictationEnd else { return }
                let action = end.heard(
                    loudness: recorder.loudness(lastSeconds: 0.1), at: ProcessInfo.processInfo.systemUptime)
                dictationEnd = end
                switch action {
                case .finish: return endOnPause(done: false)
                case .check(let pause, let seconds): check(recorder.recent(seconds: seconds), pause: pause)
                case nil: break
                }
            }
        }
    }

    /// Transcribes the short burst before a pause, on this Mac, to hear whether it was
    /// "done". Every speech engine is an actor, so this and a dictation's own transcription
    /// never run at once: at worst the dictation waits for this one (a clip of ~1 s).
    private func check(_ window: [Float], pause: Int) {
        // Silence never reaches a model.
        guard let engine = speechModels.engine, Audio.loudness(window) >= Audio.silence else { return }
        Task { [weak self] in
            let text = (try? await engine.transcribe(Audio.trimmingQuietEnd(window))) ?? ""
            guard let self, phase == .listening, let end = dictationEnd else { return }
            if end.said(text, pause: pause) == .finish { endOnPause(done: true) }
        }
    }

    /// `done`: it ended because the last word was "done", which is then cut. After a
    /// plain 2 s pause a final "done" is the user's ("The build is done.").
    private func endOnPause(done: Bool) {
        guard phase == .listening, woke != nil else { return }
        endedOnDone = done
        handle(.ended)
    }

    /// The dictation's recording is over, however it ended. Call after its `recorder.stop`
    /// is queued on `audio`, so a listener turned on meanwhile opens the mic after it closes.
    func dictationEnded() {
        ending?.cancel()
        ending = nil
        dictationEnd = nil
        if wakeListener == nil { useWakeWord(asking: false) }
    }
}
