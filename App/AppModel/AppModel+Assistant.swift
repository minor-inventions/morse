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
import MorseSpeech
import MorseVoice
import MorseWake

/// The assistant (docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md):
/// the assistant's key (⌥⇧Space unless changed) or the wake word, then a spoken answer about the front window or
/// anything else, pointing at what it's talking about (ADR 0028). The stages live in
/// MorseKit; this file starts them and stops them.
extension AppModel {
    /// Hidden switch: after each answer, save what Morse sent and how each mark was found
    /// to `~/Library/Application Support/Morse/Debug/` (the newest 20), only on this Mac
    /// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md):
    /// `defaults write fyi.savi.morse assistantDebugSnapshots -bool YES`.
    static let debugSnapshotsKey = "assistantDebugSnapshots"
    /// Hidden switch: number the controls on the picture that's sent (Set-of-Mark). Off:
    /// the benchmark found it doesn't help enough to pay for (docs/research/assistant-locator.md).
    /// `defaults write fyi.savi.morse assistantNumberedPictures -bool YES`.
    static let numberedPicturesKey = "assistantNumberedPictures"
    /// Send a woken question in the pause where it's heard finished, 0.4 s before the turn
    /// ends, and drop it if the user talks on (ADR 0035). About 0.3 s sooner; costs a
    /// thrown-away request when the pause wasn't the end. On by default since 2026-12-10
    /// (Savi's call); hidden switch to turn it off:
    /// `defaults write fyi.savi.morse assistantEarlyQuestions -bool NO`.
    static let earlyQuestionsKey = "assistantEarlyQuestions"

    /// An agent that can keep history should never receive a guess made during a pause.
    var earlyQuestions: Bool {
        assistant.connection?.item.agent != true
            && (AppDefaults.shared.object(forKey: Self.earlyQuestionsKey) as? Bool ?? true)
    }

    /// Listens for the assistant's keys and the wake word only while a model is picked
    /// (ADR 0037): with the assistant off, ⌥⇧Space reaches other apps and the mic stays closed.
    func useAssistant() {
        if assistant.isOn {
            loadVoice()
            // Tapped questions end on Smart Turn too, wake word or not. Best effort: without
            // it, they end on the 2 s pause or the key.
            if turnDetector == nil { turnDetector = try? SmartTurn() }
        }
        useAskKeys()
        useWakeWord(asking: false)
        checkKeyAccess()  // A lone assistant key needs Accessibility only while it's heard.
    }

    /// A question is coming (the assistant key, or "ask" heard while the user talks): start
    /// looking at the screen and open the connection to the brain now, so neither waits
    /// until they stop (ADR 0035). The look keeps ADR 0016's checks, and `ask` checks again.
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

    /// One off-main-thread look at the allowed front window (ADR 0025).
    func startLooking() {
        guard !assistant.spokenQuestionsOnly, let front = frontApp, !passwordShowing(fresh: false) else {
            return screen = nil
        }
        guidance.watchScroll()
        let pictures = assistant.seesPictures
        let selection = phase == .listening && start.asks
        let numbered = AppDefaults.shared.bool(forKey: Self.numberedPicturesKey)
        let turn = turn
        let privacy = privacy
        let settings = assistant
        let expected = guidance.guide?.checking == true ? guidance.window : nil
        screen = Task.detached {
            defer { turn?.mark(.screenRead) }
            guard var look = ScreenReader.observe(front, includeSelection: selection, matching: expected),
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

    /// A private screen at any check rules out Ask for this take (ADR 0025).
    func passwordShowing(fresh: Bool = true) -> Bool {
        if fresh { privacy.refresh() }
        return privacy.privateScreen
    }

    /// The question is in (`Route` said so): look if not already looking, then answer out loud.
    func ask(_ question: String, checking: Bool = false) {
        // "Thanks" or "mm-hmm" in a conversation: nothing to ask (ADR 0040).
        if handledInConversation(question) { return dropSpeculation() }
        // Checked again now: a woken question was transcribed after the facts were read.
        // A question already sent in the pause (ADR 0035), if it's this one.
        let early = speculation.flatMap { $0.question == question ? $0.early : nil }
        if early == nil { dropSpeculation() } else { speculation = nil }
        if early != nil { turn?.sentEarly() }
        guard !passwordShowing() else {
            early?.cancel()
            Task { await early?.value?.answer.cancel() }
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
        phase = .looking
        keyMonitor.catchEscape(true)
        let previousConversation = conversation?.id
        let answerTurn = joinConversation()
        // The canceller from a conversation's first question (ADR 0040); the voice goes out
        // through it once it's running.
        startCanceller()
        let speaker = makeSpeaker()
        // In a conversation the board and page stay up for this answer to add to (ADR 0040).
        marks?.clear()
        if previousConversation != answerTurn.conversationID {
            board?.clear()
            page?.clear()
            board = nil
            page = nil
        }
        // What the brain may use (ADR 0038): the canvas only for cloud brains (ADR 0036), and
        // its block-everything rule is compiled while the brain thinks.
        let canAct = !guidance.pinned && assistantMayAct
        let capabilities =
            spokenOnly ? Capabilities() : .standard(cloud: assistant.brain == .cloud, actions: canAct)
        let canvas = capabilities.offers("canvas", TurnFacts(cloud: capabilities.cloud))
        if canvas { Task { await OverlayPage.prepare() } }
        let released = released
        let app = frontName
        let bundleID = frontBundleID
        let front = frontApp
        let log = log
        let voice = voice
        let provider = assistant.destination
        let revision = assistant.selectionRevision
        let mac = macActions
        let pointing = AppDefaults.shared.bool(forKey: Self.debugSnapshotsKey) ? PointingLog() : nil
        let timeline = turn
        turn = nil
        let task = Task { [weak self] in
            let prepared = await early?.value
            let look: ScreenReader.Observation?
            if let prepared { look = prepared.look } else { look = await looking?.value }
            let seen = look?.window.isCurrent == true ? look?.screen : nil
            if let prepared { timeline?.mark(.requestSent, at: prepared.answer.sent) }
            // Sizes only, never what was on screen.
            log.info("assistant: looked at \(seen?.summary ?? "nothing", privacy: .public)")
            // Only for the turn that's still current: one stopped while looking draws nothing.
            guard !Task.isCancelled, self?.speaker === speaker, self?.conversation?.id == answerTurn.conversationID
            else {
                prepared?.answer.cancel()
                if checking { return }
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
                prepared?.answer.cancel()
                self?.stopAnswer(ending: true)
                return
            }
            if checking, self?.prepareCheck(seen) != true { return }
            let stage = look.flatMap { self?.markStage(for: $0) }
            self?.marks = stage
            let board = spokenOnly ? nil : (self?.board ?? self?.boardStage(over: seen?.window, of: front))
            board?.hold()
            self?.board = board
            let page = canvas ? (self?.page ?? self?.pageStage(over: seen?.window, of: front)) : nil
            page?.hold()
            self?.page = page
            var asked =
                self?.conversation?.question(question, screen: seen, capabilities: capabilities)
                ?? Question(text: question, screen: seen, capabilities: capabilities)
            if let guide = self?.guidance.guide, guide.checking {
                asked.screenUnchanged = false
                asked.text = guide.instruction
            }
            asked.page = BoardStyle.canvasPage
            let turn = AssistantTurn(
                assistant: prepared?.answer ?? model, voice: voice, output: speaker, provider: provider, drawing: stage,
                board: board, page: page,
                log: pointing,
                timeline: timeline,
                carried: AssistantTurn.Carried(
                    board: self?.conversation?.board, page: self?.conversation?.page == true, keep: true),
                actions: Actions.for(asked, on: mac))
            // Counts only (ADR 0040).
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
                        self.answerStarting(speaker)
                    }
                case .sentence(let words):
                    Task { @MainActor in
                        guard let self, self.speaker === speaker else { return }
                        if self.playing.count == 2 { self.playing.removeFirst() }
                        self.playing.append(words)
                    }
                case .firstText: break
                }
            }
            // Timings, counts and the error's kind: never the question or the answer.
            log.info(
                "assistant: \(turn.assistant.name, privacy: .public) via \(turn.voice.name, privacy: .public), first text \(answer.firstText?.milliseconds ?? -1, privacy: .public) ms, first audio \(answer.firstAudio?.milliseconds ?? -1, privacy: .public) ms, \(answer.sentences, privacy: .public) sentences, \(answer.marks, privacy: .public) marks (\(answer.droppedMarks, privacy: .public) dropped), \(answer.boardPieces, privacy: .public) board pieces (\(answer.droppedBoard, privacy: .public) dropped), canvas \(answer.canvas, privacy: .public) (\(answer.pageCharacters, privacy: .public) characters), actions \(answer.actions, privacy: .public) (\(answer.refusedActions, privacy: .public) not run), error \(String(describing: answer.error), privacy: .public), stopped \(answer.stopped, privacy: .public)"
            )
            // Stage names and milliseconds only (ADR 0035). Notice, so macOS keeps it, and in
            // the turns file for `just turn-times` (ADR 0046).
            if let timeline {
                log.notice("\(timeline.summary, privacy: .public)")
                // Kept only while history is (ADR 0046).
                if self?.keepHistory == true {
                    let record = timeline.record(brain: model.name, voice: turn.voice.name)
                    Task.detached(priority: .utility) {
                        do { try TurnLog.standard.add(record) } catch {
                            log.error("turn times not kept: \(error.localizedDescription, privacy: .public)")
                        }
                    }
                }
            }
            // The cloud voice failed and this Mac's took over: said out loud, and kept in the status line.
            let fallback = (turn.voice as? FallbackVoice).flatMap { voice in
                voice.failure.map { FallbackVoice.hint($0, provider: voice.primary.name) }
            }
            self?.answered(
                question, answer: answer, app: app, bundleID: bundleID, speaker: speaker,
                turn: answerTurn, voiceHint: fallback, look: seen == nil ? nil : look, checking: checking)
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

    /// The answer is over, or was stopped: back to idle, and into history (ADR 0013, 0026).
    private func answered(
        _ question: String, answer: AssistantTurn.Answer, app: String, bundleID: String?, speaker: Speaker,
        turn: Conversation.Turn, voiceHint: String? = nil, look: ScreenReader.Observation? = nil, checking: Bool = false
    ) {
        if checking, !acceptsCheck(speaker, turn) { return }
        conversation?.add(question, answer, at: ProcessInfo.processInfo.systemUptime, from: turn)
        // Only if this turn is still the current one: a new request may have started.
        if self.speaker === speaker {
            if phase == .looking || phase == .answering {
                phase = .idle
                status =
                    answer.error.map { $0.spoken(provider: assistant.destination) } ?? voiceHint ?? "Ready. \(howTo)"
                keyMonitor.catchEscape(false)
                // Played to the end: listen for more. A pass or an error ends it (ADR 0040).
                if answer.passed {
                    endConversation(.passed)
                } else if answer.error != nil {
                    endConversation(.failed)
                } else if !answer.stopped {
                    offerGuidance(question, answer: answer, look: look)
                    openWindow()
                }
            }
            activeAnswer = nil
            playing = []
            answerEnded()
        }
        // Checks are in-memory walkthrough turns, never synthetic entries in spoken history.
        guard !checking, !answer.text.isEmpty else { return }
        AppDefaults.shared.set(true, forKey: HomeTips.askedKey)  // Home's "Try this" ends, history on or off.
        recent.add(question, app: app, bundleID: bundleID, answer: answer.text)
        if keepHistory { saveHistory() }
    }

    /// The key, Esc, a click or the wake word: stop talking at once. The conversation and its
    /// board stay for the next question unless `ending` (Esc, ADR 0040).
    func stopAnswer(ending: Bool = false) {
        discardLook()
        dropSpeculation()
        let answer = activeAnswer
        activeAnswer = nil
        playing = []
        answer?.task.cancel()
        marks?.clear()
        if ending { endConversation(.escape) }
        if !keepsPictures {
            board?.clear()
            page?.clear()
        }
        answerEnded()
        if let speaker = answer?.speaker { Task { await speaker.stop() } }
        phase = .idle
        status = "Stopped. \(howTo)"
        keyMonitor.catchEscape(false)
    }

    /// The picked voice on this Mac once it's ready, Apple's voice until then (ADR 0027, 0034).
    var macVoice: any TextToSpeech { localVoice?.voice ?? appleVoice }

    /// The voice for one answer: the cloud voice the user picked, with this Mac's behind it
    /// for when it fails (ADR 0033), or this Mac's when none is picked or its key is gone.
    /// Reads the cloud voice's key from the Keychain, so it's made only when a question is asked.
    var voice: any TextToSpeech {
        guard let cloud = assistant.makeCloudVoice() else { return macVoice }
        return FallbackVoice(cloud, else: macVoice)
    }

    /// Loads the picked voice on this Mac (Kokoro or Phonon) in the background, downloading it
    /// the first time from its pinned commit. The first sentence after loading is slow, so one
    /// is said silently. Called again when the pick changes; the old voice speaks until then.
    func loadVoice() {
        let pick = assistant.localVoice
        guard localVoice?.pick != pick, loadingVoice == nil, !AppDefaults.snapshotting else { return }
        let log = log
        loadingVoice = Task { [weak self] in
            do {
                let voice = try await LocalVoices.load(pick)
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
