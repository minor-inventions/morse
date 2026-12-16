import AVFoundation
import Foundation
import MorseAgent
import MorseAudio
import MorseContext
import MorseCore
import MorseModels
import MorseOverlay
import MorsePipeline
import MorseTurnTaking

/// The end of a hands-free question (the assistant's key tapped): it ends once Smart Turn
/// hears it finished, on a 2 s pause, or on the key, the pill or Esc.
extension AppModel {
    /// Every 100 ms while a question listens hands-free (the assistant's key tapped): how
    /// loud the last slice was, for `DictationEnd`, which asks Smart Turn at each pause.
    func watchEnding() {
        ending?.cancel()
        ahead = nil
        // Only with an assistant to ask: the model's quick end is for questions.
        dictationEnd = DictationEnd(
            started: ProcessInfo.processInfo.systemUptime, judging: assistant.isOn && turnDetector != nil)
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
                case .finish: return endOnPause()
                case .judge(let pause, let seconds): judge(pause: pause, seconds: seconds)
                // "Done" doesn't end a question; the screen read and warm-up
                // already started at the key.
                case .check, .peek, nil: break
                }
            }
        }
    }

    /// A short pause in a question: Smart Turn hears whether the user is done, and meanwhile
    /// everything said so far is transcribed, so the text is ready if they are. The turn ends
    /// at once only if it's done, it's still a question (the dictation key can switch it), and
    /// the words don't trail off.
    private func judge(pause: Int, seconds: Double) {
        guard let detector = turnDetector, let samples = recorder.prefix(maxSeconds: 600) else { return }
        let window = Array(samples.suffix(Int(seconds * Double(Audio.sampleRate))))
        guard Audio.loudness(window) >= Audio.silence else { return }
        let snapshot = AheadTranscript(
            take: take, pause: pause, sampleEnd: samples.count, text: transcribeAhead(samples))
        ahead = snapshot
        let started = TurnTimeline.now
        Task { [weak self] in
            let finished = await Task.detached { try? detector.finished(window) }.value
            let heard = await snapshot.text.value
            // The watcher can be stopped and restarted on a key switch within the same take.
            guard let self, phase == .listening, var end = dictationEnd, let finished,
                snapshot.matches(take: take, pause: end.pause), ahead?.text == snapshot.text
            else { return }
            let question = heard != nil && start.asks
            // Smart Turn hears the sound; the words can still say it isn't over ("… and um").
            let open = heard.map { OpenEnd.open($0) } ?? true
            // Scores and times only.
            log.debug(
                "turn end: \(finished, format: .fixed(precision: 2), privacy: .public) after \(Int((TurnTimeline.now - started) * 1000), privacy: .public) ms, question \(question, privacy: .public), open \(open, privacy: .public)"
            )
            let complete = finished >= detector.threshold && question && !open
            let action = end.judged(complete: complete, pause: pause, at: TurnTimeline.now)
            dictationEnd = end
            // It'll end in a moment unless they talk on: ask now, if switched on.
            if complete, action != .finish, let heard, earlyQuestions {
                speculate(heard, pause: pause)
            }
            if action == .finish { endOnPause() }
        }
    }

    /// Sends the question in the pause where Smart Turn and the words both said it's over,
    /// 0.4 s before the turn ends on its own, under the same checks as `ask` (a model picked,
    /// nothing private on screen). The answer is held until the end; if the user talks on,
    /// it's dropped. The question is the one `ask` will get from this transcript.
    private func speculate(_ heard: String, pause: Int) {
        // A follow-up's question carries the conversation, which an early one doesn't.
        guard takes.canPrepareQuestion, speculation == nil, conversation == nil, let pipeline = pipeline() else {
            return
        }
        let routing = Routing(start: start)
        guard case .ask(let question) = pipeline.route(heard, place: place, edges: nil, routing: routing),
            !question.isEmpty, !passwordShowing(), let model = try? assistant.makeAssistant()
        else { return }
        if screen == nil { startLooking() }
        let looking = askPointer.focused(screen)
        let id = take
        let capabilities = Capabilities.standard(cloud: assistant.brain == .cloud, actions: assistantMayAct)
        let early = Task { () -> (answer: EarlyAnswer, look: ScreenReader.Observation?)? in
            let look = await looking?.value
            let seen = look?.screen
            guard !Task.isCancelled, takes.recording == id, !passwordShowing(), look?.window.isCurrent != false,
                seen?.sentPicture == nil || assistant.seesPictures
            else { return nil }
            return (
                EarlyAnswer(
                    model,
                    question: Question(
                        text: question, screen: seen, capabilities: capabilities, page: BoardStyle.canvasPage)
                ), look
            )
        }
        speculation = (pause, question, askPointer.focus, early)
        log.debug("assistant: question sent early")
    }

    /// The early question wasn't the one asked: cancel it and throw away its answer.
    func dropSpeculation() {
        guard let early = speculation?.early else { return }
        speculation = nil
        turn?.droppedEarly()
        early.cancel()
        Task { await early.value?.answer.cancel() }
    }

    /// Transcribes everything recorded so far on this Mac, with the dictation's words.
    private func transcribeAhead(_ samples: [Float]) -> Task<String?, Never> {
        let pipeline = pipeline()
        let lookup = preparedContext
        return Task {
            guard let pipeline, Audio.loudness(samples) >= Audio.silence else { return nil }
            let context = await lookup?.value.context ?? Context()
            return try? await pipeline.transcribe(samples, context: context)
        }
    }

    /// No more listening for the end of this take: the key ends it.
    func stopWatchingEnding() {
        ending?.cancel()
        ending = nil
        dictationEnd = nil
        ahead = nil
    }

    /// The question is over: Smart Turn heard it finished, or a long pause.
    private func endOnPause() {
        guard phase == .listening, dictationEnd != nil else { return }
        handle(.ended)
    }

    /// The dictation's recording is over, however it ended. Call after its `recorder.stop`
    /// is queued on `audio`, so a listener turned on meanwhile opens the mic after it closes.
    func dictationEnded() {
        stopWatchingEnding()
        if taking == .ask, !start.asks, !assistant.isOn { useAskKeys() }
        if taking == .dictate, start.asks, !dictationEnabled { useDictationKeys() }
    }
}
