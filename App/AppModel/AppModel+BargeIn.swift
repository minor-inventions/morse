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
        guard duplex == nil, !cancellerSilent,
            AppDefaults.shared.object(forKey: Self.echoCancellerKey) as? Bool ?? true,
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
            if on { self?.watchCanceller(duplex, listener: listener) }
            return on
        }
    }

    /// The conversation is over: back to the plain mic, at the usual threshold.
    func stopCanceller() {
        cancellerWatch?.cancel()
        cancellerWatch = nil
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

    /// Hidden switch: false turns off cutting in by voice on speakers (dip first), in case it
    /// misbehaves. Headphones aren't affected.
    static let speakerBargeInKey = "assistantSpeakerBargeIn"

    /// Fail safe: the canceller's mic carrying nothing at all for `deadAfter` seconds means
    /// Morse can't hear the user through it. Outside an answer (whose voice plays through it),
    /// go back to the usual mic, and skip the canceller for the rest of this run.
    static let cancellerDeadAfter = 2.0

    private func watchCanceller(_ duplex: Duplex, listener: WakeListener) {
        cancellerWatch?.cancel()
        cancellerWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, self.duplex === duplex else { return }
                guard phase != .answering, phase != .looking,
                    listener.heardOnlyZeros(for: Self.cancellerDeadAfter)
                else { continue }
                cancellerSilent = true
                // A reason and a time only.
                log.error("conversation: canceller's mic silent for 2 s, back to the usual mic for this run")
                return stopCanceller()
            }
        }
    }

    /// Morse is about to talk: on speakers with the canceller on, its own voice mustn't wake
    /// it, and speech over it dips it first (ADR 0040). Without the canceller, speakers stay on
    /// the wake word and the key.
    func answerStarting(_ speaker: Speaker) {
        let headphones = OutputDevice.isHeadphones
        let cancelling = duplex?.isRunning == true
        if cancelling, !headphones { wakeListener?.require(SelfWake.whilePlaying) }
        let speakersOn = AppDefaults.shared.object(forKey: Self.speakerBargeInKey) as? Bool ?? true
        let mode =
            headphones
            ? "voice"
            : !cancelling
                ? "ignored-because-speakers (no canceller), wake word or key only"
                : speakersOn ? "dip first" : "ignored-because-speakers (switched off), wake word or key only"
        // Kinds only: what the user can cut in with on this output.
        log.info(
            "barge-in: output \(OutputDevice.kind, privacy: .public), canceller \(cancelling, privacy: .public), \(mode, privacy: .public)"
        )
        if headphones {
            watchBargeIn(speaker, speakers: false)
        } else if cancelling, speakersOn {
            watchBargeIn(speaker, speakers: true)
        }
    }

    /// Morse stopped talking: the usual threshold, and no more listening for barge-in.
    func answerEnded() {
        bargeIn?.cancel()
        bargeIn = nil
        wakeListener?.require(WakeModel.bundled.threshold)
    }

    /// The mic's loudness while Morse talks (`BargeIn`). On speakers, the first second of
    /// the answer is only listened to, for the echo the canceller leaves; the gate starts above it.
    private func watchBargeIn(_ speaker: Speaker, speakers: Bool) {
        guard let listener = wakeListener, listener.isListening else { return }
        let background = listener.background
        let userLevel = conversation?.userLevel
        var rules = speakers ? nil : BargeIn(background: background, userLevel: userLevel)
        var echo: [Float] = []
        var started: Double?
        bargeIn?.cancel()
        bargeIn = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled, self.speaker === speaker else { return }
                guard phase == .answering else { continue }
                let now = ProcessInfo.processInfo.systemUptime
                let level = listener.loudness(last: 0.05)
                guard var current = rules else {
                    echo.append(level)
                    if now - (started ?? now) >= BargeIn.echoWindow {
                        rules = BargeIn(background: max(background, BargeIn.echo(echo)), userLevel: userLevel)
                    }
                    if started == nil { started = now }
                    continue
                }
                let action = current.heard(loudness: level, at: now)
                rules = current
                switch action {
                case .duck:
                    bargeInCount.dips += 1
                    speaker.duck(true)
                case .resume:
                    bargeInCount.resumes += 1
                    speaker.duck(false)
                case .judge(let since):
                    judgeBargeIn(since: now - since, listener: listener, speaker: speaker, speakers: speakers)
                case nil: break
                }
            }
        }
    }

    /// What was said over the answer, `ago` seconds since it began: transcribed on this Mac.
    /// Words stop the answer and become the next question; "stop" or "never mind" stop it
    /// and wait for one; "mm-hmm" or nothing lets it go on (the voice comes back up).
    private func judgeBargeIn(since ago: Double, listener: WakeListener, speaker: Speaker, speakers: Bool) {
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
            // On speakers, words that are Morse's own sentences heard back don't count.
            let verdict = BargeIn.verdict(text, playing: speakers ? playing : [])
            // Which kind only, never what was said.
            log.info("barge-in: \(verdict.rawValue, privacy: .public)")
            switch verdict {
            case .backchannel: bargeInCount.backchannels += 1
            case .echo: bargeInCount.echoes += 1
            case .closer:
                bargeInCount.closers += 1
                stopAnswer()
                openWindow()
            case .question:
                bargeInCount.stops += 1
                stopAnswer()
                followedUp(since: ProcessInfo.processInfo.systemUptime - began)
            }
        }
    }
}
