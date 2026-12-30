import Foundation
import MorseContext
import MorseDictation
import MorseSpeech
import Synchronization
import Testing

@testable import MorseModels
@testable import MorseShell

/// Records every request. Lists come from the OpenRouter fixture. `fails` drops requests;
/// `hangs` holds them until `resume` finishes or they're cancelled.
private final class Wire: HTTP {
    let requests = Mutex<[URLRequest]>([])
    let fails: Mutex<Bool>
    let hangs: Mutex<Bool>
    let cancelled = Mutex(0)
    let hung = AsyncStream<Void>.makeStream()
    private let held = Mutex<[AsyncStream<Void>.Continuation]>([])

    init(fails: Bool = false, hangs: Bool = false) {
        self.fails = Mutex(fails)
        self.hangs = Mutex(hangs)
    }

    var sent: [String] {
        requests.withLock { $0.map { "\($0.httpMethod!) \($0.url!.host()!)\($0.url!.path())" }.sorted() }
    }

    func resume() { held.withLock { $0.forEach { $0.finish() } } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        if fails.withLock({ $0 }) { throw URLError(.networkConnectionLost) }
        if hangs.withLock({ $0 }) {
            // One stream each: cancelling one request must not let the other go.
            let wait = AsyncStream<Void>.makeStream()
            held.withLock { $0.append(wait.continuation) }
            hung.continuation.yield()
            for await _ in wait.stream {}
            if Task.isCancelled {
                cancelled.withLock { $0 += 1 }
                throw URLError(.cancelled)
            }
        }
        let get = request.httpMethod == "GET"
        return try await ProviderTestHTTP { get ? RouterFixture.catalog($0) : (404, "") }.send(request)
    }
}

/// The limit covers the wait for the main actor too, which is most of a minute on a busy CI Mac.
@MainActor
@Suite(.timeLimit(.minutes(5))) struct ListsAheadTests {
    private let fixture = ProviderFixture()
    private let folder = TestFolder()
    // Use this for route preparation too. These tests check requests, not whether
    // the runner schedules the fixture before the 500 ms discovery deadline.
    private let clock = ManualClock()

    private static let lists = ["GET openrouter.ai/api/v1/endpoints/zdr", "GET openrouter.ai/api/v1/models"]
    private static let post = "POST openrouter.ai/api/v1/chat/completions"

    private func session(
        _ wire: Wire, _ provider: CleanupProvider = .openRouter, model: String = "text"
    ) throws -> DictationSession {
        let providers = fixture.reopen(http: wire)
        providers.cleanup.provider = provider
        providers.cleanup.model = provider == .anthropic ? CleanupModel.claudeHaiku.id : model
        providers.cleanup.enabled = true
        if let account = providers.cleanup.account { try fixture.keys.setKey("fixture", for: account) }
        return DictationSession(
            audio: DispatchQueue(label: "test"),
            speechModels: SpeechModels(defaults: fixture.defaults) { _, _ in FixedSpeech(text: "") },
            providers: providers, words: UserWords(folder: folder.url))
    }

    /// Key-down, without the mic.
    private func press(_ session: DictationSession, isPrivate: Bool = false) throws -> Int {
        let started = session.takes.begin()
        let take = try #require(started)
        session.loadListsAhead(for: take, sleeper: clock, isPrivate: { _ in isPrivate })
        return take
    }

    /// Waits for `task`, and stops it if the time limit stops the test. `task.value` alone would wait forever.
    private func finish(_ task: Task<Void, Never>?) async {
        await withTaskCancellationHandler {
            await task?.value
        } onCancel: {
            task?.cancel()
        }
    }

    private func hold(_ session: DictationSession) async throws {
        let task = try #require(session.listsAhead)
        try await clock.waitForTimers()
        clock.advance(by: DictationSession.listsAfter)
        await finish(task)
    }

    @Test("After a second of talking only OpenRouter's two public lists are fetched, with no key or text")
    func held() async throws {
        let wire = Wire()
        let session = try session(wire)
        _ = try press(session)
        try await clock.waitForTimers()
        clock.advance(by: .milliseconds(999))
        #expect(wire.sent.isEmpty)
        clock.advance(by: .milliseconds(1))
        await finish(session.listsAhead)
        #expect(wire.sent == Self.lists)
        #expect(
            wire.requests.withLock { $0.allSatisfy { $0.httpBody == nil && $0.allHTTPHeaderFields?.isEmpty ?? true } })
        _ = try? await session.cleanup.makeCleanup().clean("ship it", backupAfter: nil, sleeper: clock)
        #expect(wire.sent == Self.lists + [Self.post])
    }

    @Test("A quick tap or an early Esc contacts nobody")
    func early() async throws {
        let wire = Wire()
        let session = try session(wire)
        for _ in 0..<5 {
            let take = try press(session)
            // The clock may only move once the timer waits on it, or nothing ever wakes the timer.
            try await clock.waitForTimers()
            session.takes.release(take)
            clock.advance(by: DictationSession.listsAfter)
            await finish(session.listsAhead)
            session.takes.remove(take)

            _ = try press(session)
            let cancelled = session.listsAhead
            try await clock.waitForTimers()
            session.cancel()
            clock.advance(by: DictationSession.listsAfter)
            await finish(cancelled)
        }
        #expect(wire.sent.isEmpty)
    }

    @Test("Other providers, local models, cleanup off and a missing or rejected key load nothing")
    func notUsed() async throws {
        let wire = Wire()
        for provider in [CleanupProvider.openAI, .anthropic, .gemini, .groq, .ollama] {
            let session = try session(wire, provider)
            _ = try press(session)
            #expect(session.listsAhead == nil)
        }
        let off = try session(wire)
        off.cleanup.enabled = false
        _ = try press(off)
        #expect(off.listsAhead == nil)
        let rejected = try session(wire)
        rejected.providers.rejectKey(.api(.openRouter))
        _ = try press(rejected)
        try await hold(rejected)
        let keyless = try session(wire)
        try fixture.keys.setKey(nil, for: try #require(keyless.cleanup.account))
        _ = try press(keyless)
        try await hold(keyless)
        #expect(wire.sent.isEmpty)
    }

    @Test("Never for a private take, even one that turned private while talking, nor practice or a chat reply")
    func skipped() async throws {
        let wire = Wire()
        for (field, input) in [(true, false), (false, true)] {
            let session = try session(wire)
            _ = session.privacy.check(current: nil, passwordField: field, secureInput: { _ in input })
            _ = try press(session)
            #expect(session.listsAhead == nil)
        }
        let turned = try session(wire)
        _ = try press(turned, isPrivate: true)
        try await hold(turned)
        let practice = try session(wire)
        practice.practiceTake = SetupDraft()
        _ = try press(practice)
        #expect(practice.listsAhead == nil)
        let reply = try session(wire)
        reply.chatTake = Chat.Draft().recording(during: UUID())
        _ = try press(reply)
        #expect(reply.listsAhead == nil)
        #expect(wire.sent.isEmpty)
    }

    @Test("Loading ahead never makes an unlisted model acceptable")
    func strict() async throws {
        let wire = Wire()
        let session = try session(wire, model: "unlisted")
        _ = try press(session)
        try await hold(session)
        await #expect(throws: CleanupError.noZeroRetention) {
            try await session.cleanup.makeCleanup().clean("ship it", backupAfter: nil, sleeper: clock)
        }
        #expect(wire.sent == Self.lists)
    }

    @Test("A failed early load leaves the cleanup to do its own lookup")
    func failure() async throws {
        let wire = Wire(fails: true)
        let session = try session(wire)
        _ = try press(session)
        try await hold(session)
        #expect(wire.sent == Self.lists)
        wire.fails.withLock { $0 = false }
        _ = try? await session.cleanup.makeCleanup().clean("ship it", backupAfter: nil, sleeper: clock)
        #expect(wire.sent == (Self.lists + Self.lists + [Self.post]).sorted())
    }

    @Test("An early load still stuck when the cleanup starts is dropped, and the lookup starts fresh")
    func stuck() async throws {
        let wire = Wire(hangs: true)
        let session = try session(wire)
        let take = try press(session)
        let task = try #require(session.listsAhead)
        try await clock.waitForTimers()
        clock.advance(by: DictationSession.listsAfter)
        for await _ in wire.hung.stream.prefix(2) {}
        wire.hangs.withLock { $0 = false }

        let job = DictationSession.ReleasedTake(session)
        session.takes.release(take)
        session.takes.supply(.init(take: job, samples: [], interrupted: false, levels: nil), for: take)
        _ = session.takes.next()
        let cleanup = try #require(session.cleanupForTake(job))
        _ = try await cleanup.preparedForCleanup(sleeper: ManualClock())
        await finish(task)
        #expect(wire.cancelled.withLock { $0 } == 2)
        #expect(wire.sent.count == 4)
    }

    @Test("Lists fetched ahead never replace what a refresh found, even when the refresh failed")
    func refreshWins() async throws {
        let wire = Wire(hangs: true)
        let router = OpenRouterCatalog(http: wire)
        let ahead = Task { await router.prefetchForCleanup() }
        for await _ in wire.hung.stream.prefix(2) {}
        wire.hangs.withLock { $0 = false }
        wire.fails.withLock { $0 = true }
        await #expect(throws: CleanupError.self) { try await router.models(refresh: true) }
        wire.fails.withLock { $0 = false }
        wire.resume()
        await finish(ahead)
        await #expect(throws: CleanupError.timeout) { try await router.currentRoute("text", for: .cleanup) }
    }
}
