import AVFoundation
import MorseAgent
import MorseAudio
import MorseContext
import MorseCore
import MorsePipeline
import MorseVoice
import MorseWake

/// Talking over Morse (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md,
/// decisions 6 and 7): Apple's echo canceller runs for the length of a conversation, so the
/// wake word is heard over Morse's voice; on speakers the wake word then needs 0.8, so Morse's
/// own voice doesn't wake it. With headphones on, talking over an answer lowers the voice, and
/// words that aren't "mm-hmm" stop it and become the next question.
extension AppModel {
    /// Hidden switch, on unless turned off: `defaults write fyi.savi.morse
    /// assistantEchoCanceller -bool NO` keeps the plain mic during conversations, if Apple's
    /// voice processing turns out to hurt Parakeet or Smart Turn on some Mac (hand test 4).
    static let echoCancellerKey = "assistantEchoCanceller"

    /// The voice's way out for this answer: through the canceller's engine while it's on.
    func makeSpeaker() -> Speaker {
        guard let duplex else { return Speaker() }
        return Speaker(through: { rate in try duplex.voice(at: rate) }, ready: cancellerReady)
    }

    /// At a conversation's first question: the wake listener's mic becomes the canceller's
    /// engine. Only while the wake word already has the mic open, so no new prompt and no new
    /// mic; never for the all-day listener.
    func startCanceller() {
        guard duplex == nil, AppDefaults.shared.object(forKey: Self.echoCancellerKey) as? Bool ?? true,
            let listener = wakeListener, listener.isListening
        else { return }
        let duplex = Duplex()
        self.duplex = duplex
        let log = log
        let audio = audio
        let device = OutputDevice.kind
        cancellerReady = Task { [weak self] in
            let on = await withCheckedContinuation { done in
                audio.async { done.resume(returning: listener.use(duplex)) }
            }
            // A yes or no, a reason with an error code, and the kind of output: nothing heard.
            let why = on ? "running" : duplex.failure ?? "the listener was busy recording"
            log.info(
                "conversation: echo canceller on \(on, privacy: .public) (\(why, privacy: .public)), output \(device, privacy: .public)"
            )
            if !on, self?.duplex === duplex { self?.duplex = nil }
            return on
        }
    }

    /// The conversation is over: back to the plain mic, at the usual threshold.
    func stopCanceller() {
        bargeIn?.cancel()
        bargeIn = nil
        cancellerReady = nil
        guard duplex != nil else { return }
        duplex = nil
        let listener = wakeListener
        let threshold = WakeModel.bundled.threshold
        audio.async {
            listener?.require(threshold)
            listener?.use(nil)
        }
    }

    /// Morse is about to talk: on speakers with the canceller on, its own voice mustn't wake it.
    func answerStarting(_ speaker: Speaker) {
        let headphones = OutputDevice.isHeadphones
        let cancelling = duplex != nil
        if cancelling, !headphones { wakeListener?.require(SelfWake.whilePlaying) }
        // Kinds only: what the user can cut in with on this output.
        log.info(
            "barge-in: output \(OutputDevice.kind, privacy: .public), canceller \(cancelling, privacy: .public), \(headphones ? "voice" : "ignored-because-speakers, wake word or key only", privacy: .public)"
        )
        if headphones { watchBargeIn(speaker) }
    }

    /// Morse stopped talking: the usual threshold, and no more listening for barge-in.
    func answerEnded() {
        bargeIn?.cancel()
        bargeIn = nil
        wakeListener?.require(WakeModel.bundled.threshold)
    }

    /// With headphones: the mic's loudness while Morse talks (`BargeIn`).
    private func watchBargeIn(_ speaker: Speaker) {
        guard let listener = wakeListener, listener.isListening else { return }
        var rules = BargeIn(background: listener.background, userLevel: conversation?.userLevel)
        bargeIn?.cancel()
        bargeIn = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled, self.speaker === speaker else { return }
                guard phase == .answering else { continue }
                let now = ProcessInfo.processInfo.systemUptime
                switch rules.heard(loudness: listener.loudness(last: 0.05), at: now) {
                case .duck:
                    log.info("barge-in: duck")
                    speaker.duck(true)
                case .resume:
                    log.info("barge-in: resume")
                    speaker.duck(false)
                case .judge(let since): judgeBargeIn(since: now - since, listener: listener, speaker: speaker)
                case nil: break
                }
            }
        }
    }

    /// What was said over the answer, `ago` seconds since it began: transcribed on this Mac.
    /// Words stop the answer and become the next question; "stop" or "never mind" stop it
    /// and wait for one; "mm-hmm" or nothing lets it go on (the voice comes back up).
    private func judgeBargeIn(since ago: Double, listener: WakeListener, speaker: Speaker) {
        let back = AVAudioTime.hostTime(forSeconds: ago)
        let now = mach_absolute_time()
        let samples = listener.samples(since: now > back ? now - back : 0)
        let pipeline = pipeline()
        let lookup = context
        let began = ProcessInfo.processInfo.systemUptime - ago
        Task { [weak self] in
            // Silence never reaches a model.
            guard let pipeline, Audio.loudness(samples) >= Audio.silence else { return }
            let context = await lookup?.value ?? Context()
            let text = (try? await pipeline.transcribe(samples, context: context)) ?? ""
            guard let self, self.speaker === speaker, phase == .answering else { return }
            let kind = Closers.kind(text)
            // Which kind only, never what was said.
            let verdict =
                kind == .backchannel
                ? "kept going (backchannel)" : kind == .closer ? "stop (closer)" : "stop (question)"
            log.info("barge-in: \(verdict, privacy: .public)")
            switch kind {
            case .backchannel: return
            case .closer:
                stopAnswer()
                openWindow()
            case nil:
                stopAnswer()
                followedUp(since: ProcessInfo.processInfo.systemUptime - began)
            }
        }
    }
}
