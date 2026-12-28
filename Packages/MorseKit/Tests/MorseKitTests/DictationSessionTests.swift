import AVFoundation
import Foundation
import MorseAudio
import MorseDictation
import MorseModels
import MorseSpeech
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
        session.takes.supply(.init(take: take, samples: [], interrupted: false, levels: nil), for: id)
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

    @Test("An assistant reply keeps its draft destination and skips cleanup after the card closes")
    func reply() {
        let session = session()
        session.chatTake = Chat.Draft().recording(during: UUID())
        let take = DictationSession.ReleasedTake(session)
        session.chatTake = nil
        #expect(take.chat?.skipsCleanup == true)
        #expect(session.cleanupForTake(take) == nil)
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
        let host = DraftHost()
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
        let host = DraftHost()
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
        let host = DraftHost()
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
        let host = DraftHost()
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
        let host = DraftHost()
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

    @Test("Switching private mode replaces the draft while speech is still in flight")
    func discardedDraft() throws {
        let session = session()
        let host = DraftHost()
        session.host = host
        session.chatTake = host.draft.recording(during: nil)
        let job = try release(session)
        host.draft = Chat.Draft()
        host.draft.edit("New question", during: nil)
        session.paste(
            "private detail", samples: [], changes: [], job: job, cleanup: nil, by: nil,
            backupSent: false, signals: [])
        #expect(host.draft.text == "New question")
    }

    @Test("Returning to the draft after a private app switch cannot restore delivery")
    func privateDraftSwitch() throws {
        let session = session()
        let host = DraftHost()
        host.expectedProblem = .privatePasteStopped
        session.host = host
        host.draft.edit("Existing question", during: nil)
        session.chatTake = host.draft.recording(during: nil)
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
        #expect(host.draft.text == "Existing question")
        #expect(job.result == .discarded)
    }

    @Test func cancelledTranscriptCannotOverwriteDraft() throws {
        let session = session()
        let host = DraftHost()
        session.host = host
        let run = UUID()
        host.draft.edit("What should I pack", during: run)
        session.chatTake = host.draft.recording(during: run)
        let job = try release(session)
        session.discard(job.id)
        session.paste(
            "for the hike?", samples: [], changes: [], job: job, cleanup: nil, by: nil,
            backupSent: false, signals: [])
        #expect(host.draft.text == "What should I pack")
        #expect(host.draft.destination == .reply(run))
        #expect(!session.isCurrent(job))
    }

    @Test func cancelDuringRecordingStopsOnce() throws {
        let session = session()
        let host = DraftHost()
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
                .init(take: job, samples: samples, interrupted: false, levels: TakeLevels(samples)))
            #expect(job.result == (amplitude == 0 ? .digitalSilence : .noWords))
        }
    }

    @Test func diagnosticsPrivacyAndFailures() async throws {
        let session = session()
        let store = VisualDiagnostics()
        session.diagnostics = store
        let job = try release(session)
        let samples: [Float] = [0, 1, -1, 1]
        let recording = DictationSession.Recording(
            take: job, samples: samples, interrupted: false, levels: TakeLevels(samples))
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
        await session.diagnose(.init(take: secret, samples: samples, interrupted: false, levels: nil))
        #expect(store.records.isEmpty)
    }

    @Test("A released reply reaches the original draft without touching history")
    func draftDelivery() async throws {
        let session = session()
        let diagnostics = VisualDiagnostics()
        session.diagnostics = diagnostics
        let host = DraftHost()
        session.host = host
        let run = UUID()
        session.chatTake = host.draft.recording(during: run)
        let job = try release(session)
        session.chatTake = nil
        _ = try #require(job.chat)
        session.paste(
            "keep going", samples: [], changes: [], job: job, cleanup: nil, by: nil, backupSent: false, signals: [])
        #expect(host.draft.destination == .reply(run))
        #expect(host.draft.text == "keep going")
        await session.diagnose(.init(take: job, samples: [], interrupted: false, levels: nil))
        let row = try #require(diagnostics.records.first)
        #expect(row.chat && row.outcome == .committed && row.feature == .dictation)
        #expect(row.durationMS == job.trace.total?.milliseconds)
        #expect(!String(decoding: try diagnostics.report(), as: UTF8.self).contains("keep going"))
        #expect(host.phase == .idle)
    }
}

@MainActor
private final class DraftHost: DictationHost {
    var draft = Chat.Draft()
    weak var session: DictationSession?
    var phase = Pill.Phase.working {
        didSet { session?.phaseChanged(to: phase) }
    }
    let howTo = ""
    let keepHistory = true
    var allowed = false
    func micAllowed() -> Bool { allowed }
    func beginDictation() -> Chat.Draft.Recording? { nil }
    var source: (any AudioSource)?
    var startedIn: [Pill.Phase] = []
    func dictationSource() -> (any AudioSource)? {
        startedIn.append(phase)
        return source
    }
    var keyResets = 0
    func resetDictationKeys() { keyResets += 1 }
    func showPill() {}
    func fail(_ problem: Problem, detail: String?) { Issue.record("Unexpected failure") }
    var suggestedSpelling: FollowUp.Spelling?
    func suggestSpelling(_ spelling: FollowUp.Spelling?) {}
    func showCopied(_ text: String, revision: Bool) { Issue.record("Unexpected clipboard preview") }
    var expectedProblem: Problem?
    var reportedProblem: Problem?
    func showResult(problem: Problem?, status: String, landed: Bool) {
        reportedProblem = problem
        #expect(problem == expectedProblem && !landed)
        phase = .idle
    }
    func askForAccessibilityOnce() { Issue.record("Unexpected paste") }
    func writeDraft(_ text: String, from recording: Chat.Draft.Recording) { draft.append(text, from: recording) }
    func dictated() {}
    func listDictation(_ text: String, front: FrontApp?) { Issue.record("Draft listed") }
    func countDictation(_ count: DailyTotals.Dictation) { Issue.record("Draft counted") }
    func saveDictation() { Issue.record("Draft saved") }
}

private final class SilentSource: AudioSource {
    let stops = Mutex(0)

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    }

    func stop() { stops.withLock { $0 += 1 } }
}
