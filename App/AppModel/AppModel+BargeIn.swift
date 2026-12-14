import AVFoundation
import MorseAgent
import MorseAudio
import MorseContext
import MorseCore
import MorsePipeline
import MorseSpeech
import MorseVoice
import MorseWake

/// Talking over Morse (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md,
/// decisions 6 and 7): an echo canceller runs for the length of a conversation, so the wake
/// word is heard over Morse's voice; on speakers the wake word then needs 0.8, so Morse's own
/// voice doesn't wake it. Talking over an answer lowers the voice, and words that aren't
/// "mm-hmm" stop it and become the next question.
///
/// On speakers the canceller is an on-Mac model (LocalVQE) on the plain mic once it's on this
/// Mac, and Apple's voice processing until then, with headphones, or when the model fails
/// (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md).
extension AppModel {
    /// Hidden switch, on unless turned off: `defaults write fyi.savi.morse
    /// assistantEchoCanceller -bool NO` keeps the plain mic during conversations, if Apple's
    /// voice processing turns out to hurt Parakeet or Smart Turn on some Mac (hand test 4).
    static let echoCancellerKey = "assistantEchoCanceller"

    /// Hidden switch, on unless turned off: `defaults write fyi.savi.morse
    /// assistantEchoModel -bool NO` uses Apple's canceller on speakers too, as before ADR 0044.
    static let echoModelKey = "assistantEchoModel"

    /// The voice's way out for this answer: through the canceller's engine while it's on.
    /// Which canceller is known only once `cancellerReady` is done, so the speaker asks then.
    func makeSpeaker() -> Speaker {
        guard let slot = cancellerSlot else { return Speaker() }
        return Speaker(
            through: { rate in
                guard let audio = slot.audio else { throw RecorderError.noMicrophone }
                return try audio.voice(at: rate)
            }, ready: cancellerReady)
    }

    /// At a conversation's first question: the wake listener's mic becomes the canceller's.
    /// Only while the wake word already has the mic open, so no new prompt and no new mic;
    /// never for the all-day listener.
    func startCanceller() {
        guard canceller == nil, cancellerSlot == nil, !cancellerSilent,
            AppDefaults.shared.object(forKey: Self.echoCancellerKey) as? Bool ?? true,
            let listener = wakeListener, listener.isListening
        else { return }
        let device = OutputDevice.kind
        let wantsModel =
            !OutputDevice.isHeadphones && !echoModelFailed
            && AppDefaults.shared.object(forKey: Self.echoModelKey) as? Bool ?? true
        let model = wantsModel ? echoModel() : nil
        let slot = CancellerSlot()
        cancellerSlot = slot
        let log = log
        let audio = audio
        cancellerReady = Task { [weak self] in
            var chosen: any ConversationAudio
            var why = "Apple's"
            if let model, let canceller = await model.value {
                await canceller.reset()
                chosen = ModelCancelledAudio(canceller: canceller)
                why = "the model"
            } else {
                chosen = Duplex()
                if wantsModel { why = "Apple's, the model isn't on this Mac yet" }
            }
            // The conversation may have ended while the model loaded.
            guard let self, self.cancellerSlot === slot else { return false }
            self.canceller = chosen
            slot.audio = chosen
            let source = chosen
            let on = await withCheckedContinuation { done in
                audio.async { done.resume(returning: listener.use(source)) }
            }
            // A yes or no, which canceller, a reason with an error code, and the kind of
            // output: nothing heard.
            let state = on ? "running" : source.failure ?? "the listener was busy recording"
            log.info(
                "conversation: echo canceller on \(on, privacy: .public) (\(state, privacy: .public)), \(why, privacy: .public), output \(device, privacy: .public)"
            )
            if !on, self.canceller === source {
                // Not running: the next question may try again, and this answer plays on its own.
                self.canceller = nil
                self.cancellerSlot = nil
                slot.audio = nil
            }
            if on { self.watchCanceller(source, listener: listener) }
            return on
        }
    }

    /// The model, loaded once per run: from disk when it's on this Mac. Otherwise its
    /// download starts now, for the next conversation, and this one gets Apple's.
    private func echoModel() -> Task<LocalVqeCanceller?, Never>? {
        if let loadingEchoModel { return loadingEchoModel }
        let log = log
        let task = Task<LocalVqeCanceller?, Never> {
            do {
                return try await LocalVqeCanceller.load()
            } catch {
                // A kind only.
                log.error(
                    "echo canceller: model didn't load (\(String(describing: type(of: error)), privacy: .public))")
                return nil
            }
        }
        loadingEchoModel = task
        guard LocalVqeCanceller.isDownloaded else {
            Task { [weak self] in
                if await task.value == nil, self?.loadingEchoModel == task { self?.loadingEchoModel = nil }
            }
            return nil
        }
        return task
    }

    /// The conversation is over: back to the plain mic, at the usual threshold.
    func stopCanceller() {
        cancellerWatch?.cancel()
        cancellerWatch = nil
        bargeIn?.cancel()
        bargeIn = nil
        cancellerReady = nil
        cancellerSlot = nil
        guard canceller != nil else { return }
        canceller = nil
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
    /// go back to the usual mic, and skip the canceller for the rest of this run. The model
    /// failing mid-conversation goes back to the usual mic too, and later conversations use
    /// Apple's canceller.
    static let cancellerDeadAfter = 2.0

    private func watchCanceller(_ canceller: any ConversationAudio, listener: WakeListener) {
        cancellerWatch?.cancel()
        cancellerWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled, self.canceller === canceller else { return }
                if canceller.kind == "model", let failure = canceller.failure {
                    echoModelFailed = true
                    // A reason only.
                    log.error(
                        "conversation: echo canceller model stopped (\(failure, privacy: .public)), back to the usual mic; Apple's from the next conversation"
                    )
                    return stopCanceller()
                }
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
        let cancelling = canceller?.isRunning == true
        let model = cancelling && canceller?.kind == "model"
        if cancelling, !headphones { wakeListener?.require(SelfWake.whilePlaying) }
        let speakersOn = AppDefaults.shared.object(forKey: Self.speakerBargeInKey) as? Bool ?? true
        let mode =
            headphones
            ? "voice"
            : !cancelling
                ? "ignored-because-speakers (no canceller), wake word or key only"
                : speakersOn
                    ? model ? "dip first, model canceller" : "dip first"
                    : "ignored-because-speakers (switched off), wake word or key only"
        // Kinds only: what the user can cut in with on this output.
        log.info(
            "barge-in: output \(OutputDevice.kind, privacy: .public), canceller \(cancelling, privacy: .public), \(mode, privacy: .public)"
        )
        if headphones {
            watchBargeIn(speaker, speakers: false)
        } else if cancelling, speakersOn {
            watchBargeIn(speaker, speakers: true, model: model)
        }
    }

    /// Morse stopped talking: the usual threshold, and no more listening for barge-in.
    func answerEnded() {
        bargeIn?.cancel()
        bargeIn = nil
        wakeListener?.require(WakeModel.bundled.threshold)
    }

    /// The mic's loudness while Morse talks (`BargeIn`). On speakers behind Apple's canceller,
    /// the first second of the answer is only listened to, for the echo it leaves; the gate
    /// starts above it. Behind the model there's no echo left to measure: the room's rule
    /// from the start (ADR 0044).
    private func watchBargeIn(_ speaker: Speaker, speakers: Bool, model: Bool = false) {
        guard let listener = wakeListener, listener.isListening else { return }
        let background = listener.background
        let userLevel = conversation?.userLevel
        var rules =
            model
            ? BargeIn.afterModel(background: background)
            : speakers ? nil : BargeIn(background: background, userLevel: userLevel)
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
        let lookup = answerContext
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
                if guidance.guide?.checking == true { return stopAnswer(ending: true) }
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

/// The conversation's canceller, once it's known, for the speaker made before it was.
final class CancellerSlot: @unchecked Sendable {
    // @unchecked: `stored` is touched only under `lock`.
    private let lock = NSLock()
    private var stored: (any ConversationAudio)?

    var audio: (any ConversationAudio)? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
