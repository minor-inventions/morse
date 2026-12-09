import AVFoundation
import Foundation
import MorseAudio
import MorseContext
import MorseCore
import MorseModels
import MorseOverlay
import MorsePipeline
import MorseWake

/// The wake word (docs/adr/0018-wake-word.md, docs/adr/0020-wake-word-in-the-app.md):
/// say it and dictation starts as if the key were tapped; it ends on a 2 s pause, on
/// "done" and a short pause, or on the key, the pill or Esc as hands-free always has. A
/// question for the assistant ends sooner, once Smart Turn hears it finished (ADR 0035).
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
        if turnDetector == nil {
            // Best effort: without it, woken turns end on the 2 s rule.
            turnDetector = try? SmartTurn()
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
        ahead = nil
        // Only with an assistant to ask: the model's quick end is for questions (ADR 0035).
        dictationEnd = DictationEnd(
            started: ProcessInfo.processInfo.systemUptime, background: background,
            judging: assistant.isOn && turnDetector != nil)
        let recorder = recorder
        ending = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled, phase == .listening, var end = dictationEnd else { return }
                let action = end.heard(
                    loudness: recorder.loudness(lastSeconds: 0.1), at: ProcessInfo.processInfo.systemUptime)
                dictationEnd = end
                // Talking again: the question sent early wasn't the whole question.
                if let early = speculation, early.pause != end.pause { dropSpeculation() }
                switch action {
                case .finish: return endOnPause(done: false)
                case .check(let pause, let seconds): check(recorder.recent(seconds: seconds), pause: pause)
                case .judge(let pause, let seconds): judge(recorder.recent(seconds: seconds), pause: pause)
                case .peek: peek()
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

    /// A short pause in a woken dictation: Smart Turn hears whether the user is done, and
    /// meanwhile everything said so far is transcribed, so the text is ready if they are.
    /// The turn ends at once only if it's done and the text is a question (ADR 0035).
    private func judge(_ window: [Float], pause: Int) {
        guard let detector = turnDetector, Audio.loudness(window) >= Audio.silence else { return }
        let text = transcribeAhead(pause: pause)
        let started = TurnTimeline.now
        Task { [weak self] in
            let finished = await Task.detached { try? detector.finished(window) }.value
            let heard = await text.value
            guard let self, phase == .listening, var end = dictationEnd, let finished else { return }
            let question = heard.map(isQuestion) ?? false
            if question { prepareToAnswer() }
            // Smart Turn hears the sound; the words can still say it isn't over ("… and um").
            let open = heard.map { OpenEnd.open(spokenEdges?.apply(to: $0) ?? $0) } ?? true
            // Scores and times only.
            log.debug(
                "turn end: \(finished, format: .fixed(precision: 2), privacy: .public) after \(Int((TurnTimeline.now - started) * 1000), privacy: .public) ms, question \(question, privacy: .public), open \(open, privacy: .public)"
            )
            let complete = finished >= detector.threshold && question && !open
            let action = end.judged(complete: complete, pause: pause, at: TurnTimeline.now)
            dictationEnd = end
            // It'll end in a moment unless they talk on: ask now, if switched on (ADR 0035).
            if complete, action != .finish, let heard, AppDefaults.shared.bool(forKey: Self.earlyQuestionsKey) {
                speculate(heard, pause: pause)
            }
            if action == .finish { endOnPause(done: false) }
        }
    }

    /// Sends the question in the pause where Smart Turn and the words both said it's over,
    /// 0.4 s before the turn ends on its own, under the same checks as `ask` (a model picked,
    /// nothing private on screen). The answer is held until the end; if the user talks on,
    /// it's dropped (ADR 0035). The question is the one `ask` will get from this transcript.
    private func speculate(_ heard: String, pause: Int) {
        guard speculation == nil, let pipeline = pipeline() else { return }
        let routing = Routing(start: start, editableFocused: editableFocused, assistantOn: assistant.isOn)
        guard case .ask(let question) = pipeline.route(heard, place: place, edges: spokenEdges, routing: routing),
            !question.isEmpty, !passwordShowing(), let model = try? assistant.makeAssistant()
        else { return }
        if screen == nil { startLooking() }
        let looking = screen
        let canvas = assistant.brain == .cloud
        let early = Task { () -> (answer: EarlyAnswer, seen: Screen?)? in
            let seen = await looking?.value
            guard !Task.isCancelled else { return nil }
            return (
                EarlyAnswer(
                    model, question: Question(text: question, screen: seen, canvas: canvas, page: BoardStyle.canvasPage)
                ), seen
            )
        }
        speculation = (pause, question, early)
        log.debug("assistant: question sent early")
    }

    /// The early question wasn't the one asked: cancel it and throw away its answer.
    func dropSpeculation() {
        guard let early = speculation?.early else { return }
        speculation = nil
        early.cancel()
        Task { await early.value?.answer.cancel() }
    }

    /// The user has talked for a second: if what's there so far is a question, start
    /// looking at the screen and opening the brain's connection while they finish.
    private func peek() {
        guard assistant.isOn, !preparedToAnswer, let end = dictationEnd else { return }
        let text = transcribeAhead(pause: end.pause, keep: false)
        Task { [weak self] in
            guard let heard = await text.value, let self, phase == .listening else { return }
            if isQuestion(heard) { prepareToAnswer() }
        }
    }

    /// Transcribes everything recorded so far on this Mac, with the dictation's words.
    /// `keep`: hold on to it as this pause's transcript, for `finish` to use.
    private func transcribeAhead(pause: Int, keep: Bool = true) -> Task<String?, Never> {
        let samples = recorder.recent(seconds: 600)
        let pipeline = pipeline()
        let lookup = context
        let task = Task<String?, Never> {
            guard let pipeline, Audio.loudness(samples) >= Audio.silence else { return nil }
            let context = await lookup?.value ?? Context()
            return try? await pipeline.transcribe(samples, context: context)
        }
        if keep { ahead = (pause, task) }
        return task
    }

    /// Whether a woken transcript so far would go to the assistant (`Route`).
    private func isQuestion(_ heard: String) -> Bool {
        let text = spokenEdges?.apply(to: heard) ?? heard
        if case .ask = Route.decide(
            start: .wake, heard: text, editableFocused: editableFocused, assistantOn: assistant.isOn)
        {
            return true
        }
        return false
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
        ahead = nil
        if wakeListener == nil { useWakeWord(asking: false) }
    }
}
