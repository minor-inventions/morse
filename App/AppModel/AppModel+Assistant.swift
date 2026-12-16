import Foundation
import MorseAgent
import MorseContext
import MorseCore
import MorseInsert
import MorseKeys
import MorseLocator
import MorseModels
import MorseOverlay
import MorsePipeline
import MorseShell
import MorseSpeech
import MorseVoice

/// The assistant:
/// the assistant's key (⌥⇧Space unless changed), then a spoken answer about the front window or
/// anything else, pointing at what it's talking about. The stages live in
/// MorseKit; this file starts them and stops them.
extension AppModel {
    /// Hidden switch: after each answer, save what Morse sent and how each mark was found
    /// to `~/Library/Application Support/Morse/Debug/` (the newest 20), only on this Mac:
    /// `defaults write fyi.savi.morse assistantDebugSnapshots -bool YES`.
    static let debugSnapshotsKey = "assistantDebugSnapshots"
    /// Hidden switch: number the controls on the picture that's sent (Set-of-Mark). Off:
    /// the benchmark found it doesn't help enough to pay for (docs/research/assistant-locator.md).
    /// `defaults write fyi.savi.morse assistantNumberedPictures -bool YES`.
    static let numberedPicturesKey = "assistantNumberedPictures"

    /// Listens for the assistant's keys only while a model is picked: with the assistant
    /// off, ⌥⇧Space reaches other apps.
    func useAssistant() {
        if assistant.isOn { loadVoice() }
        useAskKeys()
        refreshKeyFeedback()
    }

    /// A question is coming (the assistant key, or a take switched to a question): start
    /// looking at the screen and open the connection to the brain now, so neither waits
    /// until they stop. The look keeps the private-screen checks (`ScreenPrivacy`), and `ask` checks again.
    func prepareToAnswer() {
        guard assistant.isOn, !preparedToAnswer, !passwordShowing(fresh: switched) else { return }
        preparedToAnswer = true
        if screen == nil { startLooking() }
        guard let url = assistant.warmupURL else { return }
        let log = log
        Task.detached {
            // A time only.
            if let took = await Warmup.connect(to: url) {
                log.info("assistant: connection open in \(took.milliseconds, privacy: .public) ms")
            }
        }
    }

    /// One off-main-thread look at the allowed front window.
    func startLooking() {
        guard !assistant.spokenQuestionsOnly, let front = frontApp, !passwordShowing(fresh: false) else {
            return screen = nil
        }
        lookWatch = scrollWatch.watch()
        let pictures = assistant.seesPictures
        let selection = phase == .listening && start.asks
        let numbered = AppDefaults.shared.bool(forKey: Self.numberedPicturesKey)
        let privacy = privacy
        let settings = assistant
        screen = Task.detached {
            guard var look = ScreenReader.observe(front, includeSelection: selection),
                !Task.isCancelled
            else { return nil }
            if pictures, let frame = look.screen.window {
                look.screen.picture = await ScreenPicture.capture(look.window, matching: frame) {
                    privacy.refresh()
                    return !privacy.privateScreen && settings.seesPictures
                }
            }
            guard !Task.isCancelled else { return nil }
            if numbered { look.screen.numbered = NumberedPicture.draw(look.screen) }
            // The brain's copy is smaller, for a quicker first word; the locator keeps this one.
            look.screen.shrinkForBrain()
            return look
        }
        if phase == .listening, start.asks, let screen {
            askPointer.start(looking: screen, front: front, privacy: privacy)
        }
    }

    /// A private screen at any check rules out Ask for this take.
    func passwordShowing(fresh: Bool = true) -> Bool {
        if fresh { privacy.refresh() }
        return privacy.privateScreen
    }

    /// The question is in (`Route` said so): look if not already looking, then answer out loud.
    func ask(_ question: String) {
        guard !passwordShowing() else {
            // Nothing is sent, not even the question.
            log.info("assistant: private window in front, nothing sent")
            endConversation(.failed)
            phase = .idle
            status = "Not while a password is on screen."
            return say(status)
        }
        let model: any Assistant
        do {
            model = try assistant.makeAssistant()
        } catch let error as AssistantError {
            return fail(.assistant(error.spoken(provider: assistant.destination)))
        } catch {
            return fail(.assistant(error.localizedDescription))
        }
        if screen == nil { startLooking() }
        let spokenOnly = assistant.spokenQuestionsOnly
        // Keep the read cancellable until the matching speaker takes delivery.
        let looking = spokenOnly ? nil : screen
        // The answer owns the look's scroll watch now: it ends with the marks.
        let watch = lookWatch
        lookWatch = nil
        phase = .looking
        keyMonitor.catchEscape(true)
        let answerTurn = joinConversation()
        let speaker = Speaker()
        marks?.clear()
        // What the brain may use: marks, unless it gets only spoken questions.
        let capabilities = spokenOnly ? Capabilities() : .standard
        let released = released
        let app = frontName
        let bundleID = frontBundleID
        let log = log
        let voice = macVoice
        let provider = assistant.destination
        let revision = assistant.selectionRevision
        let pointing = AppDefaults.shared.bool(forKey: Self.debugSnapshotsKey) ? PointingLog() : nil
        let task = Task { [weak self] in
            let look = await looking?.value
            let seen = look?.window.isCurrent == true ? look?.screen : nil
            // Sizes only, never what was on screen.
            log.info("assistant: looked at \(seen?.summary ?? "nothing", privacy: .public)")
            // Only for the turn that's still current: one stopped while looking draws nothing.
            guard !Task.isCancelled, self?.speaker === speaker, self?.conversation?.id == answerTurn.conversationID
            else {
                self?.scrollWatch.stop(watch)
                var stopped = AssistantTurn.Answer()
                stopped.stopped = true
                self?.answered(
                    question, answer: stopped, app: app, bundleID: bundleID, speaker: speaker,
                    turn: answerTurn)
                return
            }
            self?.screen = nil
            // A stopped answer carries its question into the next exchange.
            // If the screen became private while we waited, end the conversation instead.
            if self?.passwordShowing() == true || (seen?.sentPicture != nil && self?.assistant.seesPictures != true) {
                self?.scrollWatch.stop(watch)
                self?.stopAnswer(ending: true)
                return
            }
            let stage = look.flatMap { self?.markStage(for: $0, watch: watch) }
            if stage == nil { self?.scrollWatch.stop(watch) }
            self?.marks = stage
            let asked =
                self?.conversation?.question(question, screen: seen, capabilities: capabilities)
                ?? Question(text: question, screen: seen, capabilities: capabilities)
            let turn = AssistantTurn(
                assistant: model, voice: voice, output: speaker, provider: provider, drawing: stage, log: pointing)
            // Counts only.
            if !asked.history.isEmpty {
                log.info(
                    "assistant: follow-up with \(asked.history.count, privacy: .public) earlier exchanges, screen unchanged \(asked.screenUnchanged, privacy: .public)"
                )
            }
            let answer = await turn.run(asked, from: released) { event in
                switch event {
                case .speaking:
                    Task { @MainActor in
                        guard let self, self.speaker === speaker, self.phase == .looking else { return }
                        self.phase = .answering
                    }
                case .sentence, .firstText: break
                }
            }
            // Timings, counts and the error's kind: never the question or the answer.
            log.info(
                "assistant: \(turn.assistant.name, privacy: .public) via \(turn.voice.name, privacy: .public), first text \(answer.firstText?.milliseconds ?? -1, privacy: .public) ms, first audio \(answer.firstAudio?.milliseconds ?? -1, privacy: .public) ms, \(answer.sentences, privacy: .public) sentences, \(answer.marks, privacy: .public) marks (\(answer.droppedMarks, privacy: .public) dropped), error \(String(describing: answer.error), privacy: .public), stopped \(answer.stopped, privacy: .public)"
            )
            self?.answered(
                question, answer: answer, app: app, bundleID: bundleID, speaker: speaker,
                turn: answerTurn)
            // Interrupting the spoken error stops the speaker, but the account still needs attention.
            if let error = answer.error { self?.providers.answerFailed(error, for: revision) }
            if let pointing, seen != nil {
                // Local only; the log line says that one was saved, never what's in it.
                let saved = await DebugSnapshot.write(pointing) != nil
                log.info("assistant: debug snapshot saved \(saved, privacy: .public)")
            }
        }
        activeAnswer = (speaker, task)
    }

    /// The answer is over, or was stopped: back to idle, and into history.
    private func answered(
        _ question: String, answer: AssistantTurn.Answer, app: String, bundleID: String?, speaker: Speaker,
        turn: Conversation.Turn
    ) {
        conversation?.add(question, answer, at: ProcessInfo.processInfo.systemUptime, from: turn)
        // Only if this turn is still the current one: a new request may have started.
        if self.speaker === speaker {
            if phase == .looking || phase == .answering {
                phase = .idle
                status =
                    answer.error.map { $0.spoken(provider: assistant.destination) } ?? "Ready. \(howTo)"
                keyMonitor.catchEscape(false)
                // Played to the end: listen for more. A pass or an error ends it.
                if answer.passed {
                    endConversation(.passed)
                } else if answer.error != nil {
                    endConversation(.failed)
                } else if !answer.stopped {
                    openWindow()
                }
            }
            activeAnswer = nil
        }
        guard !answer.text.isEmpty else { return }
        AppDefaults.shared.set(true, forKey: HomeTips.askedKey)  // Dismiss the Ask tip even when history is off.
        recent.add(question, app: app, bundleID: bundleID, answer: answer.text)
        if keepHistory { saveHistory() }
    }

    /// The key, Esc or a click: stop talking at once. The conversation stays for the next
    /// question unless `ending` (Esc).
    func stopAnswer(ending: Bool = false) {
        discardLook()
        let answer = activeAnswer
        activeAnswer = nil
        answer?.task.cancel()
        marks?.clear()
        if ending { endConversation(.escape) }
        if let speaker = answer?.speaker { Task { await speaker.stop() } }
        phase = .idle
        status = "Stopped. \(howTo)"
        keyMonitor.catchEscape(false)
    }

    /// The picked voice on this Mac once it's ready, Apple's voice until then.
    var macVoice: any TextToSpeech { localVoice?.voice ?? appleVoice }

    /// Loads the voice on this Mac (Kokoro) in the background, downloading it
    /// the first time from its pinned commit. The first sentence after loading is slow, so one
    /// is said silently. Called again when the pick changes; the old voice speaks until then.
    func loadVoice() {
        let pick = assistant.localVoice
        guard localVoice?.pick != pick, loadingVoice == nil, !AppDefaults.snapshotting else { return }
        let log = log
        loadingVoice = Task { [weak self] in
            do {
                // Kokoro is the only voice on this Mac (`LocalVoice`).
                let voice = try await KokoroVoice.load()
                _ = try? await voice.speak("Morse is ready to answer your questions.")
                self?.localVoice = (voice, pick)
            } catch {
                log.error("\(pick.name, privacy: .public) didn't load: \(error.localizedDescription, privacy: .public)")
            }
            self?.loadingVoice = nil
            // Picked again while this one loaded.
            if self?.assistant.localVoice != pick { self?.loadVoice() }
        }
    }

    /// Says one short line that isn't an answer (why Morse didn't send anything).
    func say(_ line: String) {
        let speaker = Speaker()
        // Always this Mac's: a line about why nothing was sent sends nothing either.
        let voice = macVoice
        let task = Task { [weak self] in
            defer {
                if let self, self.speaker === speaker {
                    self.activeAnswer = nil
                    self.keyMonitor.catchEscape(false)
                }
            }
            guard !Task.isCancelled, let audio = try? await voice.speak(line), self?.speaker === speaker else { return }
            try? await speaker.play(audio)
            await speaker.drain()
        }
        activeAnswer = (speaker, task)
        keyMonitor.catchEscape(true)
    }
}
