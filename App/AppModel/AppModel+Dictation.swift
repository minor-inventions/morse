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
    func listen(front: FrontApp?) {
        guard listeningKeys.enabled(taking) else { return trigger.reset() }
        guard speechModels.engine != nil else {
            status = "Still getting ready. Try again in a moment."
            return trigger.reset()
        }
        let route: Route.Start = taking == .dictate ? .dictationKey : pendingWake != nil ? .wake : .assistantKey
        guard phase == .idle || phase == .problem || phase == .working,
            let take = takes.begin(route)
        else { return trigger.reset() }
        guard micAllowed() else {
            takes.remove(take)
            return trigger.reset()
        }
        phase = .listening
        start = route
        switched = false
        // A dictation ends the assistant's conversation; a question joins it (ADR 0040).
        if start.asks {
            interruptGuidance()
            closeWindow()
        } else {
            endConversation(.dictation)
        }
        lookUpContext(front)
        if !start.asks && !privacy.secret && cleanup.enabled && cleanup.source == .onDevice {
            Task { await cleanup.prewarmLocal() }
        }
        let recorder = recorder
        // The wake word's listener has the mic while it's on: record from it, not a second time.
        var source = wakeSource()
        // An assistant turn's timing line (ADR 0035): from the wake, or the key going down.
        turn = assistant.isOn && start.asks ? TurnTimeline() : nil
        preparedToAnswer = false
        turn?.mark(.wake, at: woke.map { AVAudioTime.seconds(forHostTime: $0.at) } ?? TurnTimeline.now)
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
                DispatchQueue.main.async { self?.micFailed(message, take: take) }
            }
        }
    }

    /// Reads the app in front now, then finds and indexes its project's words
    /// and warms the speech model while the user talks.
    func lookUpContext(_ front: FrontApp?) {
        place = Place(front)
        frontName = front?.name ?? ""
        frontBundleID = front?.bundleID
        privacy = TakePrivacy(front: front)
        let secureInputOn = IsSecureEventInputEnabled()
        privacy.refresh()
        discardLook()
        // Kinds and flags only, for `just live-test --app` and bug reports: never the text.
        log.info(
            "front: \(self.frontBundleID ?? "none", privacy: .public) as \(self.place.rawValue, privacy: .public), password field \(self.privacy.passwordField, privacy: .public), secure input \(secureInputOn, privacy: .public), held by this app \(self.privacy.secureInput, privacy: .public)"
        )
        prepareWords(front)
    }

    func prepareWords(_ front: FrontApp?) {
        answerContext = nil
        if start.asks && assistant.spokenQuestionsOnly {
            preparedContext = nil
            return
        }
        let pipeline = pipeline()
        let lookup = projectLookup
        let log = log
        // Code names near the cursor (ADR 0017), never from a password field or under secure input.
        let nearby: (@Sendable () -> String?)? = privacy.secret ? nil : { @Sendable in NearbyText.read(in: front?.pid) }
        preparedContext = Task.detached {
            let started = ContinuousClock.now
            let context = await Context.lookUp(front, with: lookup, nearby: nearby)
            guard !Task.isCancelled else { return PreparedContext(context) }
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
        if takes.recording == take {
            discardTrial()
            preparedContext?.cancel()
            preparedContext = nil
            trigger.reset()
            keyMonitor.catchEscape(false)
            timer?.cancel()
            dictationEnded()
        } else {
            // The key already came up. This arrives on the same serial queue
            // as the stop callback, before an empty clip could reach speech.
            guard takes.awaitingAudio(take) else { return }
        }
        takes.remove(take)
        if takes.isEmpty {
            takes.pendingProblem = nil
            fail(.micWontStart, detail: message)
        } else {
            takes.pendingProblem = .micWontStart
            if takes.recording == nil {
                phase = .working
                status = "Working…"
            }
            processNext()
        }
    }

    /// Esc, or the dictation key used for a shortcut like ⌥e: throw the audio away.
    func cancel() {
        guard let id = takes.recording else { return }
        discardLook()
        dropSpeculation()
        takes.remove(id)
        discardTrial()
        preparedContext?.cancel()
        preparedContext = nil
        let recorder = recorder
        audio.async { _ = recorder.stop() }
        trigger.reset()
        timer?.cancel()
        keyMonitor.catchEscape(false)
        endConversation(.escape)
        if takes.isEmpty {
            showResult(status: "Cancelled. \(howTo)")
        } else {
            phase = .working
            status = "Working…"
        }
        dictationEnded()
    }

    /// Close the mic and transcribe. After hands-free, quiet at the end (up to
    /// the two minutes that stopped it) is cut first: silence never reaches a model.
    func finish(trimQuiet: Bool, stalled: Bool = false, endedByVoice: Bool = false) {
        guard phase == .listening, let take = takes.recording else { return }
        released = .now
        if start.asks {
            // A late circle or a move during the final pause changes the question.
            if let early = speculation, early.focus != askPointer.focus { dropSpeculation() }
            screen = askPointer.focused(screen, final: true)
        }
        let job = ReleasedTake(self, endedByVoice: endedByVoice)
        let trial = paused
        discardTrial()
        let trace = job.trace
        takes.release(take, as: job.start)
        preparedContext = nil
        phase = .working
        let recorder = recorder
        turn?.mark(.lastSpeech, at: dictationEnd?.lastSpeech ?? TurnTimeline.now)
        turn?.mark(.endDecided)
        // A take that ended with no ending of its own was ended by the key (ADR 0035).
        turn?.ended(by: dictationEnd?.ending ?? .key)
        let ahead = ahead
        let dictating = !start.asks
        let pause = dictationEnd?.pause
        let phraseEnd = woke == nil ? 0 : Int(WakeListener.preRoll * Double(Audio.sampleRate))
        audio.async { [weak self] in
            let (heard, interrupted) = recorder.stopRecording(trace: trace)
            let recording: Recording
            if dictating, stalled || interrupted {
                recording = Recording(
                    take: job, samples: Audio.trimmingQuietEnd(heard), interrupted: true,
                    trial: nil, transcript: nil, after: nil)
            } else if let trial {
                // The trial rechecks the whole flushed recording before trimming.
                recording = Recording(
                    take: job, samples: heard, interrupted: false,
                    trial: trial, transcript: nil, after: AfterPhrase(heard, start: phraseEnd))
            } else {
                let final = AheadTranscript.finalAudio(
                    heard, ahead: ahead, take: take, pause: pause, trimQuiet: trimQuiet, trace: trace)
                recording = Recording(
                    take: job, samples: final.samples, interrupted: false,
                    trial: nil, transcript: final.transcript, after: AfterPhrase(heard, start: phraseEnd))
            }
            let hop = ContinuousClock.now
            DispatchQueue.main.async {
                trace.add("to main", from: hop)
                self?.takes.supply(recording, for: take, interrupted: recording.interrupted)
                self?.processNext()
            }
        }
        // Stop on the audio queue before waiting on Accessibility. The recording
        // can only return through the main queue after this privacy check.
        job.privacy.refresh()
        dictationEnded()
    }

    /// Cleanup has started: if it's still going after `slowCleanupAfter`, the pill names
    /// who it's waiting on. A backup request (#55) changes nothing here.
    func cleaningStarted(_ job: ReleasedTake) {
        guard isCurrent(job), phase == .working, job.matchesCleanup(cleanup) else { return }
        let name = cleanup.shownName
        slowCleanup?.cancel()
        slowCleanup = Task { [weak self] in
            try? await Task.sleep(for: Self.slowCleanupAfter)
            guard let self, isCurrent(job), phase == .working, job.matchesCleanup(cleanup), let name else { return }
            cleaningWith = name
            showPill()
        }
    }

    func transcribe(_ recording: Recording) async {
        let job = recording.take
        let trace = job.trace
        let lookup = job.lookup
        let transcript = await recording.transcript?.value
        guard isCurrent(job) else { return }
        do {
            // Usually ready long before the key comes up. After a quick tap it
            // may not be: paste on time without the project's words.
            var prepared = PreparedContext(Context(frontApp: job.front))
            if let lookup {
                let ready = await trace.measure("context") {
                    await Context.ready(lookup, within: Self.longestContextWait)
                }
                if let ready { prepared = ready } else { log.info("context words weren't ready; pasted without them") }
            }
            // A password, or anything said under the front app's secure input, never goes to a provider.
            guard isCurrent(job) else { return }
            guard let speech = speechModels.engine else { return showResult(problem: .modelFailed) }
            let secret = job.privacy.refresh(field: false)
            let final = recording.trial?.finalAudio(
                recording.samples, take: job.id, start: job.start, secret: secret,
                speech: speech, context: prepared.context, endedByVoice: job.endedByVoice, trace: trace)
            let samples = final?.samples ?? recording.samples
            let pipeline = pipeline(speech: final?.speech ?? speech, job: job)
            let mode = Mode.next(cleanupOn: pipeline.cleanup != nil, secret: secret)
            let result = try await pipeline.run(
                samples, prepared: prepared, mode: mode, trace: trace, edges: job.edges,
                routing: Routing(start: job.start),
                transcript: transcript,
                cleaningStarted: { [weak self] in Task { @MainActor in self?.cleaningStarted(job) } })
            guard isCurrent(job) else { return }
            if job.start.asks, case .skip = result.outcome {
                turn = nil
                dropSpeculation()
            }
            switch result.outcome {
            case .skip(.micBlocked):
                showResult(problem: .noSound)
            case .skip(let why):
                logUnanswered(recording, silence: why == .silence)
                showResult(status: why == .silence ? "Didn't hear anything. \(howTo)" : "Didn't catch any words.")
                if job.start.asks { openWindow() }
            case .ask(let question):
                guard job.assistantRevision == assistant.selectionRevision else {
                    dropSpeculation()
                    turn = nil
                    endConversation(.escape)
                    showResult(status: "Assistant model changed. Ask again.")
                    return
                }
                // An older dictation's notice must not appear on a later turn.
                takes.pendingProblem = nil
                // Barge-in still uses the lookup's words, even if they arrived after the deadline.
                if let lookup { answerContext = Task { await lookup.value.context } }
                turn?.mark(.transcribed)
                turn?.mark(.routed)
                ask(question)
                noteUserLevel(samples)
            case .paste(let text):
                await waitForClipboard()
                paste(
                    text, seconds: Double(samples.count) / Double(Audio.sampleRate), job: job,
                    cleanup: !job.withheldCleanup && job.sameDestination(cleanup) ? result.cleanup : nil,
                    by: pipeline.cleanup?.name,
                    backupSent: result.cleanupBackupSent,
                    signals: result.cleanupSignals)
            }
        } catch {
            guard isCurrent(job) else { return }
            if job.start.asks { dropSpeculation() }
            showResult(problem: .transcribeFailed)
        }
    }

    /// A take that ended with nothing pasted and nothing asked: why, and how loud the
    /// recording was after the phrase. A reason and levels only.
    func logUnanswered(_ recording: Recording, silence: Bool) {
        let after = recording.after
        let why = Unanswered.reason(silence: silence, after: after, nothingSaid: recording.take.nothingSaid)
        let kind = recording.take.start.asks ? "question" : "dictation"
        let levels = after?.summary ?? "no levels"
        log.info(
            "\(kind, privacy: .public): nothing came of it (\(why.rawValue, privacy: .public)); \(levels, privacy: .public)"
        )
    }
}
