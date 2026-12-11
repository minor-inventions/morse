import AVFoundation
import AppKit
import Carbon
import MorseAudio
import MorseContext
import MorseCore
import MorsePipeline
import MorseWake

/// One dictation: open the mic, look up what's in front, close the mic, transcribe.
extension AppModel {
    func listen() {
        guard speechModels.engine != nil else {
            status = "Still getting ready. Try again in a moment."
            return trigger.reset()
        }
        guard phase == .idle || phase == .problem else { return trigger.reset() }
        guard micAllowed() else { return trigger.reset() }
        phase = .listening
        start = taking == .dictate ? .dictationKey : pendingWake != nil ? .wake : .assistantKey
        // A dictation ends the assistant's conversation; a question joins it (ADR 0040).
        if start.asks { closeWindow() } else { endConversation(.dictation) }
        lookUpContext()
        take += 1
        let take = take
        let recorder = recorder
        // The wake word's listener has the mic while it's on: record from it, not a second time.
        var source = wakeSource()
        // An assistant turn's timing line (ADR 0035): from the wake, or the key going down.
        turn = assistant.isOn && start.asks ? TurnTimeline() : nil
        preparedToAnswer = false
        turn?.mark(.wake, at: woke.map { AVAudioTime.seconds(forHostTime: $0.at) } ?? TurnTimeline.now)
        // The assistant's key and the wake word always ask: look and open the brain's
        // connection while they talk (ADR 0037).
        if start.asks { prepareToAnswer() }
        announceStart()
        #if DEBUG || LIVE_TEST
            if let feed = liveTestFeed {
                liveTestFeed = nil
                source = try? PlayedAudio(contentsOf: feed.url, gain: feed.gain)
            }
        #endif
        let played = source
        audio.async { [weak self] in
            do {
                try recorder.start(from: played)
                Task { @MainActor in await self?.watchForMicStall(take: take) }
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in self?.micFailed(message, take: take) }
            }
        }
    }

    /// Reads the app in front now, then finds and indexes its project's words
    /// and warms the speech model while the user talks.
    func lookUpContext() {
        let front = FrontApp.current()
        place = Place(front)
        frontName = front?.name ?? ""
        frontBundleID = front?.bundleID
        frontApp = front
        let secureInputOn = IsSecureEventInputEnabled()
        secureInput = SecureInput.isSecret(front: front)
        passwordField = FocusedField.isPassword()
        screen = nil
        // Kinds and flags only, for `just live-test --app` and bug reports: never the text.
        log.info(
            "front: \(self.frontBundleID ?? "none", privacy: .public) as \(self.place.rawValue, privacy: .public), password field \(self.passwordField, privacy: .public), secure input \(secureInputOn, privacy: .public), held by this app \(self.secureInput, privacy: .public)"
        )
        let pipeline = pipeline()
        let lookup = projectLookup
        let log = log
        // Code names near the cursor (ADR 0017), never from a password field or under secure input.
        let nearby: (@Sendable () -> String?)? = passwordField || secureInput ? nil : { @Sendable in NearbyText.read() }
        answerContext = nil
        preparedContext = Task.detached {
            let started = ContinuousClock.now
            let context = await Context.lookUp(front, with: lookup, nearby: nearby)
            // Also when there's no project: switching back from a terminal changes the list.
            let prepared = await pipeline?.prepare(context) ?? PreparedContext(context)
            if !context.words.entries.isEmpty {
                // Counts and times only: never which project or which names.
                log.info(
                    "context words: \(context.words.entries.count, privacy: .public) ready in \(started.duration(to: .now).milliseconds, privacy: .public) ms"
                )
            }
            return prepared
        }
    }

    func micFailed(_ message: String, take: Int) {
        guard take == self.take, phase == .listening || phase == .working else { return }
        preparedContext = nil
        trigger.reset()
        keyMonitor.catchEscape(false)
        timer?.cancel()
        fail(.micWontStart, detail: message)
        dictationEnded()
    }

    /// Esc, or the dictation key used for a shortcut like ⌥e: throw the audio away.
    func cancel() {
        dropSpeculation()
        guard phase == .listening else { return }
        preparedContext = nil
        let recorder = recorder
        audio.async { _ = recorder.stop() }
        trigger.reset()
        endConversation(.escape)
        phase = .idle
        dictationEnded()
        status = "Cancelled. \(howTo)"
    }

    /// Close the mic and transcribe. After hands-free, quiet at the end (up to
    /// the two minutes that stopped it) is cut first: silence never reaches a model.
    func finish(trimQuiet: Bool, stalled: Bool = false) {
        guard phase == .listening else { return }
        released = .now
        let trace = Trace()
        self.trace = trace
        phase = .working
        let recorder = recorder
        let edges = spokenEdges
        turn?.mark(.lastSpeech, at: dictationEnd?.lastSpeech ?? TurnTimeline.now)
        turn?.mark(.endDecided)
        // A take that ended with no ending of its own was ended by the key (ADR 0035).
        turn?.ended(by: dictationEnd?.ending ?? .key)
        let ahead = ahead
        let take = take
        let dictating = !start.asks
        let pause = dictationEnd?.pause
        // For the log if nothing comes of it: whether anyone talked after the phrase, and how
        // loud the recording was after it (levels only).
        nothingSaid = dictationEnd.map { $0.lastSpeech == nil } ?? false
        let phraseEnd = woke == nil ? 0 : Int(WakeListener.preRoll * Double(Audio.sampleRate))
        audio.async { [weak self] in
            let (heard, interrupted) = recorder.stopRecording(trace: trace)
            if dictating, stalled || interrupted {
                let partial = Audio.trimmingQuietEnd(heard)
                Task { @MainActor in await self?.recoverInterrupted(partial, take: take, edges: edges) }
                return
            }
            // The tail can contain speech the ending watcher never polled (ADR 0035).
            let final = AheadTranscript.finalAudio(
                heard, ahead: ahead, take: take, pause: pause, trimQuiet: trimQuiet, trace: trace)
            let after = AfterPhrase(heard, start: phraseEnd)
            let hop = ContinuousClock.now
            Task { @MainActor in
                trace.add("to main", from: hop)
                self?.afterPhrase = after
                await self?.transcribe(
                    final.samples, cut: heard.count - final.samples.count, edges: edges,
                    transcript: await final.transcript?.value)
            }
        }
        dictationEnded()
    }

    /// Cleanup has started: if it's still going after `slowCleanupAfter`, the pill names
    /// who it's waiting on. A backup request (#55) changes nothing here.
    func cleaningStarted() {
        guard phase == .working else { return }
        let name = cleanup.shownName
        slowCleanup?.cancel()
        slowCleanup = Task { [weak self] in
            try? await Task.sleep(for: Self.slowCleanupAfter)
            guard let self, !Task.isCancelled, phase == .working, let name else { return }
            cleaningWith = name
            showPill()
        }
    }

    /// `cut`: samples trimmed off the end as quiet, for the log. `edges`: what a dictation
    /// the wake word started cuts off its text.
    /// `transcript`: what was already heard in these samples, in the pause before the end.
    func transcribe(_ samples: [Float], cut: Int, edges: SpokenEdges? = nil, transcript: String? = nil) async {
        let trace = trace
        // Not working any more if the mic failed to start: keep that message.
        guard phase == .working else { return }
        let lookup = preparedContext
        preparedContext = nil
        guard let pipeline = pipeline() else { return }
        do {
            // Usually ready long before the key comes up. After a quick tap it
            // may not be: paste on time without the project's words.
            var prepared = PreparedContext(Context(place: place))
            if let lookup {
                let ready = await trace.measure("context") {
                    await Context.ready(lookup, within: Self.longestContextWait)
                }
                if let ready { prepared = ready } else { log.info("context words weren't ready; pasted without them") }
            }
            // A password, or anything said under the front app's secure input, never goes to a provider.
            let secure = secureInput || SecureInput.isSecret(front: frontApp)
            let secret = secure || passwordField
            if cut > 0 { log.info("cut \(cut * 1000 / Audio.sampleRate) ms of quiet off the end") }
            let result = try await pipeline.run(
                samples, prepared: prepared, mode: Mode(cleanup, secret: secret), trace: trace, edges: edges,
                routing: Routing(start: start),
                transcript: transcript,
                cleaningStarted: { [weak self] in Task { @MainActor in self?.cleaningStarted() } })
            if case .ask = result.outcome {
            } else {
                turn = nil
                dropSpeculation()
            }
            if case .skip(let why) = result.outcome, why != .micBlocked { logUnanswered(silence: why == .silence) }
            switch result.outcome {
            case .skip(.micBlocked):
                fail(.noSound)
            case .skip(.silence):
                phase = .idle
                status = "Didn't hear anything. \(howTo)"
                openWindow()
            case .skip(.noWords):
                phase = .idle
                status = "Didn't catch any words."
                openWindow()
            case .ask(let question):
                // Barge-in still uses the lookup's words, even if they arrived after the deadline.
                if let lookup { answerContext = Task { await lookup.value.context } }
                turn?.mark(.transcribed)
                turn?.mark(.routed)
                ask(question)
                noteUserLevel(samples)
            case .paste(let text):
                await paste(
                    text, seconds: Double(samples.count) / Double(Audio.sampleRate), secureAtRelease: secure,
                    cleanup: result.cleanup, by: pipeline.cleanup?.name, backupSent: result.cleanupBackupSent,
                    signals: result.cleanupSignals)
            }
        } catch {
            dropSpeculation()
            fail(.transcribeFailed, detail: error.localizedDescription)
        }
    }

    /// A take that ended with nothing pasted and nothing asked: why, and how loud the
    /// recording was after the phrase. A reason and levels only.
    func logUnanswered(silence: Bool) {
        let after = afterPhrase
        let why = Unanswered.reason(silence: silence, after: after, nothingSaid: nothingSaid)
        let kind = start.asks ? "question" : "dictation"
        let levels = after?.summary ?? "no levels"
        log.info(
            "\(kind, privacy: .public): nothing came of it (\(why.rawValue, privacy: .public)); \(levels, privacy: .public)"
        )
    }
}
