import AVFoundation
import Foundation
import MorseAudio
import MorseDictation
import MorseModels
import MorseSpeech
import MorseText
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseShell

@MainActor
@Suite struct DictationSessionTests {
    private let fixture = ProviderFixture()
    private let folder = TestFolder()

    private func session() -> DictationSession {
        let models = SpeechModels(defaults: fixture.defaults) { _, _ in FixedSpeech(text: "") }
        let providers = fixture.providers
        providers.cleanup.enabled = true
        providers.cleanup.provider = .anthropic
        providers.cleanup.model = CleanupModel.claudeHaiku.id
        return DictationSession(
            audio: DispatchQueue(label: "test"), speechModels: models, providers: providers,
            words: UserWords(folder: folder.url))
    }

    private func release(_ session: DictationSession) throws -> DictationSession.ReleasedTake {
        let started = session.takes.begin()
        let id = try #require(started)
        let take = DictationSession.ReleasedTake(session)
        session.takes.release(id)
        session.takes.supply(.init(take: take, samples: [], levels: nil), for: id)
        let recording = session.takes.next()
        return try #require(recording).take
    }

    @Test(arguments: ["com.t3tools.t3code", "com.apple.Safari"])
    func switchedComposer(_ bundle: String) throws {
        let app = FrontApp(name: "Fixture", bundleID: bundle, pid: 41)
        let focus = FocusedField.Focus.role("AXTextArea")
        let start = FocusedField.Identity("composer A" as CFString, focus: focus)
        let session = session()
        session.privacy = TakePrivacy(front: app)
        session.startingField = start
        let job = try release(session)
        session.startingField = nil
        func result(_ end: FocusedField.Identity?) -> PasteTarget.Decision {
            job.pasteTarget(focus: focus, field: end).decision(frontPID: app.pid, allowed: true)
        }
        let other = FocusedField.Identity("composer B" as CFString, focus: focus)
        #expect(result(other) == .copyForLater)
        #expect(result(start) == .paste(41, concealed: false))
        #expect(result(nil) == .paste(41, concealed: false))
        _ = job.privacy.check(current: app, passwordField: true, secureInput: { _ in false })
        #expect(result(other) == .discard(.privatePasteStopped))
        #expect(!FocusedField.Identity.changed(from: nil, to: other))
        #expect(FocusedField.Identity("container" as CFString, focus: .role("AXWebArea")) == nil)
    }

    @Test("Practice never inherits automatic cleanup, even when another model is enabled")
    func practice() throws {
        let session = session()
        let draft = SetupDraft()
        session.practiceTake = draft
        let job = try release(session)
        session.practiceTake = nil
        #expect(job.practice === draft)
        #expect(session.cleanup.enabled)
        #expect(session.cleanupForTake(job) == nil)
    }

    @Test("Only a label ready at release can spell this dictation")
    func releasedLabels() async throws {
        let session = session()
        let pipeline = Pipeline(speech: FixedSpeech(text: "react query"))
        let empty = PreparedContext(Context())
        await session.readWindow { "react-query" }.value
        let first = try release(session)
        session.preparedContext = nil
        let result = try await pipeline.run(testTone, prepared: first.spellingContext(empty), mode: .dictate)
        #expect(result.outcome == .paste("react-query"))
        session.takes.remove(first.id)

        let (stream, signal) = AsyncStream.makeStream(of: String.self)
        let late = session.readWindow {
            for await value in stream { return value }
            return "react-query"
        }
        let second = try release(session)
        session.preparedContext = nil
        signal.yield("react-query")
        signal.finish()
        await late.value
        #expect(late.isCancelled)
        let next = try await pipeline.run(testTone, prepared: second.spellingContext(empty), mode: .dictate)
        #expect(next.outcome == .paste("react query"))
        #expect(session.windowLabels.entries.isEmpty)
        let project = PreparedContext(Context(words: WordList(parsing: "react query -> Project")))
        #expect(second.spellingContext(project).context.words.spell("react query") == "Project")
    }

    @Test("Practice and a late password check discard completed spelling hints")
    func discardHints() async throws {
        let session = session()
        let prepared = PreparedContext(Context())
        await session.readWindow { "react-query" }.value
        let job = try release(session)
        #expect(job.spellingContext(prepared).context.windowWords.spell("react query") == "react-query")
        _ = job.privacy.check(current: nil, passwordField: true) { _ in false }
        #expect(job.spellingContext(prepared).context.windowWords.entries.isEmpty)
        session.takes.remove(job.id)
        session.privacy = TakePrivacy(front: nil)
        session.practiceTake = SetupDraft()
        let practice = try release(session)
        #expect(!practice.windowLabels.entries.isEmpty)
        #expect(practice.spellingContext(prepared).context.windowWords.entries.isEmpty)
    }

    @Test("Replacing a credential after release withholds the transcript even at the same destination")
    func credential() throws {
        let session = session()
        let take = DictationSession.ReleasedTake(session)
        #expect(take.maySend(session.cleanup))
        try fixture.providers.saveKey("test-key", for: .api(.anthropic))
        #expect(take.sameDestination(session.cleanup))
        #expect(!take.maySend(session.cleanup))
        #expect(take.withheldCleanup)
    }

    @Test("A password discovered after release still blocks cleanup for that take")
    func password() {
        let session = session()
        let take = DictationSession.ReleasedTake(session)
        _ = session.privacy.check(current: nil, passwordField: true, secureInput: { _ in false })
        session.privacy = TakePrivacy(front: nil)
        #expect(session.cleanupForTake(take) == nil)
        #expect(take.withheldCleanup)
    }

    @Test("A credential change cancels dispatch before the captured provider runs")
    func sendCheck() async throws {
        let session = session()
        let take = try release(session)
        // No key at capture, so even a broken guard can only reach Unavailable(.noKey).
        let cleanup = try #require(session.cleanupForTake(take))
        try session.providers.saveKey("new-key", for: .api(.anthropic))
        await #expect(throws: CancellationError.self) { try await cleanup.clean("test") }
        #expect(take.withheldCleanup)
    }

    @Test("A take knows a model on this Mac can't reword, so the pipeline doesn't ask it for nothing")
    func localTake() throws {
        fixture.providers = ProviderSettings(
            defaults: fixture.defaults, keys: fixture.keys, cleaner: LocalTextTests.Engine(isInstalled: true))
        let session = session()
        #expect(try #require(session.cleanupForTake(DictationSession.ReleasedTake(session))).rewords)
        #expect(session.providers.selectLocalCleanup(.downloaded))
        #expect(try !#require(session.cleanupForTake(DictationSession.ReleasedTake(session))).rewords)
    }

    @Test("Release after losing the host drains the source once and discards the recording")
    func detachedHost() throws {
        let session = session()
        let mic = SilentSource()
        let started = session.takes.begin()
        _ = try #require(started)
        try session.recorder.start(from: mic)
        session.finish(trimQuiet: false)
        session.finish(trimQuiet: false)
        session.audio.sync {}
        #expect(!session.busy)
        #expect(mic.stops.withLock { $0 } == 1)
    }

    // The app ends a task on screen when the session asks where the audio comes from.
    @Test("A press while an earlier take is still going, or without the microphone, never reaches the audio")
    func refusedPress() {
        let host = TestDictationHost()
        host.phase = .idle
        let busy = session()
        busy.host = host
        host.allowed = true
        _ = busy.takes.begin()
        #expect(!busy.listen(front: nil))

        let denied = session()
        denied.host = host
        host.allowed = false
        #expect(!denied.listen(front: nil))
        #expect(!denied.busy)
        #expect(host.startedIn.isEmpty && host.phase == .idle)
    }

    @Test("A press that starts asks for the audio once, already listening, so the pill times the new take")
    func startedPress() {
        let host = TestDictationHost()
        host.phase = .idle
        host.allowed = true
        host.source = SilentSource()
        let session = session()
        session.host = host
        #expect(session.listen(front: nil))
        #expect(host.startedIn == [.listening])
        session.cancel()
        session.audio.sync {}
        #expect(!session.busy)
    }

    enum StopEvent: CaseIterable {
        case phaseChange, keyRelease, handsFreeWatch
    }

    @Test("An error during recording stops the mic without replacing the error", arguments: StopEvent.allCases)
    func recordingError(event: StopEvent) async throws {
        let session = session()
        let host = TestDictationHost()
        session.host = host
        let mic = SilentSource()
        let started = session.takes.begin()
        let take = try #require(started)
        host.phase = .listening
        try session.recorder.start(from: mic)

        // Exercise the two fallback paths without forwarding the phase change.
        if event == .phaseChange { host.session = session }
        host.phase = .problem
        switch event {
        case .phaseChange: break
        case .keyRelease: session.finish(trimQuiet: false)
        case .handsFreeWatch: await session.watchForMicStall(take: take)
        }
        session.audio.sync {}
        #expect(mic.stops.withLock { $0 } == 1)
        #expect(!session.busy)
        #expect(host.phase == .problem)
        session.finish(trimQuiet: false)
        #expect(host.keyResets == 1)
    }

    @Test("A normal release keeps the take for transcription when the host switches to working")
    func normalRelease() throws {
        let session = session()
        let host = TestDictationHost()
        session.host = host
        host.session = session
        let mic = SilentSource()
        let started = session.takes.begin()
        let take = try #require(started)
        host.phase = .listening
        try session.recorder.start(from: mic)

        session.finish(trimQuiet: false)
        #expect(host.phase == .working)
        #expect(session.takes.awaitingAudio(take))
        #expect(host.keyResets == 0)
        session.audio.sync {}
        #expect(mic.stops.withLock { $0 } == 1)
    }

    @Test func cancelBeforeRecorderReturns() throws {
        let session = session()
        let host = TestDictationHost()
        session.host = host
        let started = session.takes.begin()
        let id = try #require(started)
        session.takes.release(id)
        session.discard(id)
        #expect(!session.busy)
        #expect(!session.takes.awaitingAudio(id))
        #expect(host.phase == .idle)
        let next = session.takes.begin()
        session.discard(id)
        #expect(session.activeTake == next && next != nil)
    }

    @Test("Coming back after a private app switch cannot restore delivery")
    func privateSwitch() throws {
        let session = session()
        let host = TestDictationHost()
        host.expectedProblem = .privatePasteStopped
        session.host = host
        let chat = FrontApp(name: "Chat", bundleID: nil, pid: 41)
        session.privacy = TakePrivacy(front: chat)
        let job = try release(session)
        let login = FrontApp(name: "Login", bundleID: nil, pid: 72)
        _ = job.privacy.check(current: login, passwordField: true) { _ in false }
        _ = job.privacy.check(current: chat, passwordField: false) { _ in false }
        session.paste(
            "private detail", samples: [], changes: [], job: job, cleanup: nil, by: nil,
            backupSent: false, signals: [])
        #expect(host.reportedProblem == .privatePasteStopped)
        #expect(job.result == .discarded)
    }

    @Test("A transcript that arrives after a cancel is pasted, counted and saved nowhere")
    func cancelledTranscript() throws {
        let session = session()
        let host = TestDictationHost()
        session.host = host
        let job = try release(session)
        session.discard(job.id)
        session.paste(
            "for the hike?", samples: [], changes: [], job: job, cleanup: nil, by: nil,
            backupSent: false, signals: [])
        #expect(!session.isCurrent(job))
        #expect(job.result != .completed)
    }

    @Test func cancelDuringRecordingStopsOnce() throws {
        let session = session()
        let host = TestDictationHost()
        session.host = host
        let mic = SilentSource()
        let started = session.takes.begin()
        let id = try #require(started)
        host.phase = .listening
        try session.recorder.start(from: mic)
        session.discard(id)
        session.discard(id)
        session.finish(trimQuiet: false)
        session.audio.sync {}
        #expect(mic.stops.withLock { $0 } == 1)
        #expect(host.keyResets == 1 && host.phase == .idle)
        #expect(!session.busy)
    }

    @Test func emptyAudioVersusNoWords() async throws {
        for amplitude: Float in [0, 0.25] {
            let session = session()
            await session.speechModels.start()
            let job = try release(session)
            let samples = [Float](repeating: amplitude, count: 16000)
            await session.transcribe(
                .init(take: job, samples: samples, levels: TakeLevels(samples)))
            #expect(job.result == (amplitude == 0 ? .digitalSilence : .noWords))
        }
    }

    @Test func diagnosticsPrivacyAndFailures() async throws {
        let session = session()
        let store = Diagnostics()
        session.diagnostics = store
        let job = try release(session)
        let samples: [Float] = [0, 1, -1, 1]
        let recording = DictationSession.Recording(
            take: job, samples: samples, levels: TakeLevels(samples))
        job.trace.measure("transcribe") {}
        job.trace.measure("sensitive arbitrary label") {}
        job.result = .noWords
        await session.diagnose(recording)
        let row = try #require(store.records.last)
        #expect(row.events.last?.code == .noWords)
        #expect(row.events.contains { $0.code == .nearFullScale })
        #expect(row.events.contains { $0.stage == .transcribe && $0.spanMS != nil })
        #expect(!String(decoding: try store.report(), as: UTF8.self).contains("sensitive"))
        job.result = .completed
        job.cleanupFailed = true
        await session.diagnose(recording)
        #expect(store.records.last?.outcome == .degraded)
        job.result = .interrupted
        await session.diagnose(recording)
        #expect(store.records.last?.outcome == .interrupted)
        store.clear()
        await session.diagnose(recording)
        #expect(store.records.isEmpty)
        let secret = DictationSession.ReleasedTake(session)
        secret.result = .completed
        _ = secret.privacy.check(current: nil, passwordField: true) { _ in false }
        await session.diagnose(.init(take: secret, samples: samples, levels: nil))
        #expect(store.records.isEmpty)
    }
}

private final class SilentSource: AudioSource {
    let stops = Mutex(0)

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    }

    func stop() { stops.withLock { $0 += 1 } }
}
