import AVFoundation
import Foundation
import MorseAudio
import MorseContext
import MorseDictation
import MorseModels
import MorseSpeech
import Synchronization
import Testing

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

    @Test("A queued request rechecks the original credential before sending or retrying")
    func sendCheck() async throws {
        let session = session()
        try session.providers.saveKey("original", for: .api(.anthropic))
        let id = try #require(session.takes.begin())
        let take = DictationSession.ReleasedTake(session)
        session.takes.release(id)
        session.takes.supply(.init(take: take, samples: [], interrupted: false, levels: nil), for: id)
        _ = try #require(session.takes.next())
        let spy = CleanupSpy()
        let guarded = TakeCleanup(provider: spy) {
            session.isCurrent(take) && take.maySend(session.cleanup)
        }
        #expect(try await guarded.clean("first") == "first")
        try session.providers.saveKey("replacement", for: .api(.anthropic))
        await #expect(throws: CancellationError.self) { try await guarded.clean("retry") }
        #expect(await spy.requests == 1)
        #expect(take.withheldCleanup)
    }

    @Test("Release after losing the host drains the source once and discards the recording")
    func detachedHost() throws {
        let session = session()
        let mic = SilentSource()
        _ = try #require(session.takes.begin())
        try session.recorder.start(from: mic)
        session.finish(trimQuiet: false)
        session.finish(trimQuiet: false)
        session.audio.sync {}
        #expect(!session.busy)
        #expect(mic.stops.withLock { $0 } == 1)
    }

    @Test("A released reply reaches the original draft without touching history")
    func draftDelivery() throws {
        let session = session()
        let host = DraftHost()
        session.host = host
        let run = UUID()
        let id = try #require(session.takes.begin())
        session.chatTake = Chat.Draft().recording(during: run)
        let job = DictationSession.ReleasedTake(session)
        session.takes.release(id)
        session.chatTake = nil
        session.takes.supply(.init(take: job, samples: [], interrupted: false, levels: nil), for: id)
        _ = try #require(session.takes.next())
        _ = try #require(job.chat)
        session.paste(
            "keep going", samples: [], changes: [], job: job, cleanup: nil, by: nil, backupSent: false, signals: [])
        #expect(host.draft.destination == .reply(run))
        #expect(host.draft.text == "keep going")
        #expect(host.phase == .idle)
    }
}

private actor CleanupSpy: Cleanup {
    nonisolated let name = "Test"
    private(set) var requests = 0

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        requests += 1
        return text
    }
}

@MainActor
private final class DraftHost: DictationHost {
    var draft = Chat.Draft()
    var phase = Pill.Phase.working
    let howTo = ""
    let keepHistory = true
    func micAllowed() -> Bool { false }
    func beginDictation() -> Chat.Draft.Recording? { nil }
    func dictationSource() -> (any AudioSource)? { nil }
    func resetDictationKeys() {}
    func showPill() {}
    func fail(_ problem: Problem, detail: String?) { Issue.record("Unexpected failure") }
    func showResult(problem: Problem?, status: String, landed: Bool) {
        #expect(problem == nil && !landed)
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
