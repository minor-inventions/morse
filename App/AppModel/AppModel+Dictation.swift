import AVFoundation
import AppKit
import Carbon
import MorseAudio
import MorseContext
import MorseCore
import MorseDictation
import MorseShell
import MorseSpeech

/// One dictation: open the mic, look up what's in front, close the mic, transcribe.
extension AppModel {
    func listen(front: FrontApp?) {
        guard dictationEnabled else { return trigger.reset() }
        guard speechModels.engine != nil else {
            status = "Still getting ready. Try again in a moment."
            return trigger.reset()
        }
        guard phase == .idle || phase == .problem || phase == .working,
            let take = takes.begin()
        else { return trigger.reset() }
        guard micAllowed() else {
            takes.remove(take)
            return trigger.reset()
        }
        chatTake = chatOpen ? pill.draft.recording(during: doing.session.runningID) : nil
        if chatOpen { doing.quiet() }
        phase = .listening
        lookUpContext(front)
        if !privacy.secret && cleanup.enabled && cleanup.source == .onDevice {
            Task { await cleanup.prewarmLocal() }
        }
        let recorder = recorder
        var source: (any AudioSource)?
        announceStart()
        #if DEBUG || LIVE_TEST
            source = takeLiveTestFeed()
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
        // Kinds and flags only, for `just live-test --app` and bug reports: never the text.
        log.info(
            "front: \(self.frontBundleID ?? "none", privacy: .public) as \(self.place.rawValue, privacy: .public), password field \(self.privacy.passwordField, privacy: .public), secure input \(secureInputOn, privacy: .public), held by this app \(self.privacy.secureInput, privacy: .public)"
        )
        prepareWords(front)
    }

    func prepareWords(_ front: FrontApp?) {
        let pipeline = pipeline()
        let lookup = projectLookup
        let log = log
        // Code names near the cursor, never from a password field or under secure input.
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
            preparedContext?.cancel()
            preparedContext = nil
            trigger.reset()
            keyMonitor.catchEscape(false)
            timer?.cancel()
        } else {
            // The key already came up. This arrives on the same serial queue
            // as the stop callback, before an empty clip could reach speech.
            guard takes.awaitingAudio(take) else { return }
        }
        takes.remove(take)
        fail(.micWontStart, detail: message)
    }

    /// Esc, or the dictation key used for a shortcut like ⌥e: throw the audio away.
    func cancel() {
        guard let id = takes.recording else { return }
        takes.remove(id)
        preparedContext?.cancel()
        preparedContext = nil
        let recorder = recorder
        audio.async { _ = recorder.stop() }
        trigger.reset()
        timer?.cancel()
        keyMonitor.catchEscape(false)
        showResult(status: "Cancelled. \(howTo)")
    }

    /// Close the mic and transcribe. After hands-free, quiet at the end (up to
    /// the two minutes that stopped it) is cut first: silence never reaches a model.
    func finish(trimQuiet: Bool, stalled: Bool = false) {
        guard phase == .listening, let take = takes.recording else { return }
        let job = ReleasedTake(self)
        let trace = job.trace
        takes.release(take)
        preparedContext = nil
        phase = .working
        let recorder = recorder
        audio.async { [weak self] in
            let (heard, interrupted) = recorder.stopRecording(trace: trace)
            let recording: Recording
            if stalled || interrupted {
                recording = Recording(
                    take: job, samples: Audio.trimmingQuietEnd(heard), interrupted: true, levels: nil)
            } else {
                let samples = trimQuiet ? trace.measure("trim") { Audio.trimmingQuietEnd(heard) } : heard
                recording = Recording(
                    take: job, samples: samples, interrupted: false, levels: TakeLevels(heard))
            }
            let hop = ContinuousClock.now
            DispatchQueue.main.async {
                trace.add("to main", from: hop)
                self?.takes.supply(recording, for: take)
                self?.processNext()
            }
        }
        // Stop on the audio queue before waiting on Accessibility. The recording
        // can only return through the main queue after this privacy check.
        job.privacy.refresh()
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
            let samples = recording.samples
            let pipeline = pipeline(speech: speech, job: job)
            let mode = Mode.next(cleanupOn: pipeline.cleanup != nil, secret: secret)
            let result = try await pipeline.run(
                samples, prepared: prepared, mode: mode, trace: trace,
                cleaningStarted: { [weak self] in Task { @MainActor in self?.cleaningStarted(job) } })
            guard isCurrent(job) else { return }
            switch result.outcome {
            case .skip(.micBlocked):
                showResult(problem: .noSound)
            case .skip(let why):
                logUnanswered(recording, silence: why == .silence)
                showResult(status: why == .silence ? "Didn't hear anything. \(howTo)" : "Didn't catch any words.")
            case .paste(let text):
                paste(
                    text, samples: samples, changes: result.changes, job: job,
                    cleanup: !job.withheldCleanup && job.sameDestination(cleanup) ? result.cleanup : nil,
                    by: pipeline.cleanup?.name,
                    backupSent: result.cleanupBackupSent,
                    signals: result.cleanupSignals)
            }
        } catch {
            guard isCurrent(job) else { return }
            showResult(problem: .transcribeFailed)
        }
    }

    /// A take that ended with nothing pasted: why, and how loud the recording was. A reason
    /// and levels only.
    func logUnanswered(_ recording: Recording, silence: Bool) {
        let why = Unanswered.reason(silence: silence, levels: recording.levels)
        let levels = recording.levels?.summary ?? "no levels"
        log.info(
            "dictation: nothing came of it (\(why.rawValue, privacy: .public)); \(levels, privacy: .public)"
        )
    }
}
