import AppKit
import MorseAudio
import MorseDo
import MorseSpeech
import os

extension DoCoordinator {
    /// Does what the take says next.
    func follow(_ step: PushToTalk.Step?) {
        switch step {
        case nil: return
        case .listen:
            log.info("key down")
            let refused = listen()
            guard !mic.recording else { return getReady() }
            // Nothing to listen with, or nothing it may do: the take ends with the press, and
            // an earlier take still being transcribed goes with it.
            _ = take.drop()
            mic.cancel()
            dropLook()
            if let refused {
                session.couldNotStart(refused.line, detail: refused.detail)
                model?.keyMonitor.catchEscape(holdsEscape)
            }
        case .finish(let held):
            log.notice("key up: held \(Int((held / .milliseconds(1)).rounded()), privacy: .public) ms")
            mic.finish()
            // A look from a long hold may be stale: taken again, still while the speech model works.
            if let early = lookAhead, early.started.duration(to: .now) > LookAhead.freshest {
                early.cancel()
                lookAhead = LookAhead(MacObserver(watchWindows: !drive))
            }
        case .drop:
            mic.cancel()
            dropLook()
            session.cancelListening()
        case .run(let task, let released):
            start(task, released: released)
        case .fail(let why):
            mic.cancel()
            dropLook()
            session.couldNotStart(why)
        }
    }

    /// Turns the mic on for a new take, or says why it can't (nil and no mic: dictation or
    /// the assistant has it).
    private func listen() -> Refusal? {
        guard let model, model.phase != .listening, model.phase != .working else { return nil }
        clearForRequest(model)
        // Spoken, it isn't the chat's: the chat stays down.
        model.chatFollowsRun = false
        guard let engine = model.speechModels.engine else {
            return Refusal("The speech model isn't ready yet")
        }
        guard model.micAccess == .allowed else {
            if model.micAccess == .notAsked { Task { await model.askForMic() } }
            return Refusal("Allow the microphone in System Settings")
        }
        if let refused = ready(model) { return refused }
        session.listening("")
        var source: any AudioSource = Microphone()
        #if DEBUG || LIVE_TEST
            if let played = model.takeLiveTestFeed() {
                source = played
                log.notice("live test: playing a recording")
            }
        #endif
        mic.start(queue: model.audio, engine: engine, source: source) { [weak self] event in
            guard let self else { return }
            switch event {
            case .partial(let text): if case .held = take.state { session.listening(text) }
            case .finished(let result): follow(take.heard(result))
            case .tooLong: follow(take.tooLong())
            }
        }
        return nil
    }
}
