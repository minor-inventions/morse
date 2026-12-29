import AppKit
import MorseAudio
import MorseDo
import MorseShell
import MorseSpeech
import os

extension DoCoordinator {
    /// The countdown’s action button takes the step without waiting.
    func goNow() { session.goNow() }

    /// Does what the take says next.
    func follow(_ step: PushToTalk.Step?) {
        switch step {
        case nil: return
        case .listen:
            log.info("key down")
            let refused = listen()
            guard !mic.recording else {
                // On this Mac only. Without a model, no request needs it.
                if answeringReview == nil, model?.assistant.brain == .cloud { AssistantIntent.getReady() }
                refresh()
                return
            }
            answeringReview = nil
            // Nothing to listen with, or nothing it may do: the take ends with the press, and
            // an earlier take still being transcribed goes with it.
            _ = take.drop()
            mic.cancel()
            if let refused {
                session.couldNotStart(refused.line, detail: refused.detail)
                model?.keyMonitor.catchEscape(holdsEscape)
            }
        case .finish(let held):
            log.notice("key up: held \(Int((held / .milliseconds(1)).rounded()), privacy: .public) ms")
            mic.finish()
            if answeringReview != nil { refresh() }
        case .drop:
            answeringReview = nil
            mic.cancel()
            refresh()
            session.cancelListening()
        case .run(let task, let released):
            if let review = answeringReview {
                answeringReview = nil
                if case .correction = session.answerReview(task, to: review), let run = session.runningID {
                    _ = reply(task, to: run)
                }
                return refresh()
            }
            start(SpokenTask.correctedOpen(task), released: released)
        case .fail(let why):
            let diagnostics = model?.diagnostics
            switch why {
            case .recording(.tooShort): diagnostics?.signal(.assistant, .audio, .incomplete)
            case .recording(.quiet): diagnostics?.signal(.assistant, .audio, .silence, outcome: .stopped)
            case .recording(.interrupted): diagnostics?.signal(.assistant, .audio, .interrupted)
            case .recording(.nothingHeard): diagnostics?.signal(.assistant, .transcribe, .noWords)
            case .tooLong: diagnostics?.signal(.assistant, .audio, .limit)
            case .recognition: diagnostics?.signal(.assistant, .transcribe, .failed)
            }
            mic.cancel()
            answeringReview = nil
            session.couldNotStart(why.line)
            refresh()
        }
    }

    /// Turns the mic on for a new take, or says why it can't (nil and no mic: dictation or
    /// the assistant has it).
    private func listen() -> Refusal? {
        guard case .held(let pressed) = take.state else { return nil }
        guard let model, model.assistant.isOn, model.phase != .listening, model.phase != .working else { return nil }
        answeringReview = session.pendingReview?.id
        if answeringReview == nil {
            clearForRequest(model)
            model.chatFollowsRun = false
        }
        guard let engine = model.speechModels.engine else {
            model.diagnostics.signal(.assistant, .modelLoad, .unavailable)
            return Refusal("The speech model isn't ready yet")
        }
        guard model.micAccess == .allowed else {
            model.diagnostics.signal(.assistant, .microphone, .blocked)
            if model.micAccess == .notAsked { Task { await model.askForMic() } }
            return Refusal("Allow the microphone in System Settings")
        }
        let source: any AudioSource
        #if DEBUG || LIVE_TEST
            do {
                if let played = try model.liveTestAudio.take() {
                    source = played
                    log.notice("live test: playing a recording")
                } else {
                    source = Microphone()
                }
            } catch {
                return Refusal("This test has no playable recording")
            }
        #else
            source = Microphone()
        #endif
        session.listening("")
        let apps = knownApps.refresh()
        mic.start(pressed: pressed, queue: model.audio, engine: engine, source: source, apps: { await apps.value }) {
            [weak self] event in
            guard let self else { return }
            switch event {
            case .partial(let text): if case .held = take.state { session.listening(text) }
            case .finished(let result):
                if answeringReview == nil, case .success(let words) = result { liveTrace()?.heard(words) }
                follow(take.heard(result))
            case .tooLong: follow(take.tooLong())
            }
        }
        return nil
    }
}
