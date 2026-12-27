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
    let resume = AsyncStream<Void>.makeStream()

    init(fails: Bool = false, hangs: Bool = false) {
        self.fails = Mutex(fails)
        self.hangs = Mutex(hangs)
    }

    var sent: [String] {
        requests.withLock { $0.map { "\($0.httpMethod!) \($0.url!.host()!)\($0.url!.path())" }.sorted() }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        if fails.withLock({ $0 }) { throw URLError(.networkConnectionLost) }
        if hangs.withLock({ $0 }) {
            hung.continuation.yield()
            for await _ in resume.stream {}
            if Task.isCancelled {
                cancelled.withLock { $0 += 1 }
                throw URLError(.cancelled)
            }
        }
        let get = request.httpMethod == "GET"
        return try await ProviderTestHTTP { get ? RouterFixture.catalog($0) : (404, "") }.send(request)
    }
}

@MainActor
@Suite struct CleanupWarmupTests {
    private let fixture = ProviderFixture()

    private func settings(_ provider: CleanupProvider, _ wire: Wire, model: String = "text") throws -> CleanupSettings {
        let providers = fixture.reopen(http: wire)
        providers.cleanup.provider = provider
        providers.cleanup.model = provider == .anthropic ? CleanupModel.claudeHaiku.id : model
        providers.cleanup.enabled = true
        if let account = providers.cleanup.account { try fixture.keys.setKey("fixture", for: account) }
        return providers.cleanup
    }

    @Test("A cloud provider gets one empty HEAD, with no key and no text")
    func connection() async throws {
        for (provider, host) in [(CleanupProvider.openAI, "api.openai.com"), (.anthropic, "api.anthropic.com")] {
            let wire = Wire()
            await CleanupWarmup().start(try settings(provider, wire))?.value
            #expect(wire.sent == ["HEAD \(host)/"])
            let request = try #require(wire.requests.withLock { $0.first })
            #expect(request.httpBody == nil && request.allHTTPHeaderFields?.isEmpty ?? true)
        }
    }

    @Test("A ChatGPT plan is warmed at OpenAI only while it's signed in")
    func plan() async throws {
        let wire = Wire()
        let id = UUID()
        let cleanup = try settings(.openAI, wire)
        cleanup.use(.chatGPT(id), model: "plan-model")
        await CleanupWarmup().start(cleanup)?.value
        #expect(wire.sent.isEmpty)
        try fixture.keys.setKey("{}", for: ChatGPTAccounts.account(id))
        await CleanupWarmup().start(cleanup)?.value
        #expect(wire.sent == ["HEAD api.openai.com/"])
    }

    @Test("OpenRouter's lists load ahead, so the cleanup itself only sends the text")
    func lists() async throws {
        let wire = Wire()
        let cleanup = try settings(.openRouter, wire)
        await CleanupWarmup().start(cleanup)?.value
        let ahead = [
            "GET openrouter.ai/api/v1/endpoints/zdr", "GET openrouter.ai/api/v1/models", "HEAD openrouter.ai/",
        ]
        #expect(wire.sent == ahead)
        #expect(wire.requests.withLock { $0.allSatisfy { $0.allHTTPHeaderFields?["Authorization"] == nil } })
        _ = try? await cleanup.makeCleanup().clean("ship it", backupAfter: nil)
        #expect(wire.sent == ahead + ["POST openrouter.ai/api/v1/chat/completions"])
    }

    @Test("Preparing ahead never makes an unlisted model acceptable")
    func strict() async throws {
        let wire = Wire()
        let cleanup = try settings(.openRouter, wire, model: "unlisted")
        await CleanupWarmup().start(cleanup)?.value
        await #expect(throws: CleanupError.noZeroRetention) {
            try await cleanup.makeCleanup().clean("ship it", backupAfter: nil)
        }
        #expect(!wire.sent.contains { $0.hasPrefix("POST") })
    }

    @Test("A failed warm-up leaves the cleanup to do its own lookup")
    func failure() async throws {
        let wire = Wire(fails: true)
        let cleanup = try settings(.openRouter, wire)
        await CleanupWarmup().start(cleanup)?.value
        #expect(wire.sent.count == 3)
        await #expect(throws: CleanupError.self) { try await cleanup.makeCleanup().clean("ship it", backupAfter: nil) }
        #expect(wire.sent.filter { $0.hasPrefix("GET") }.count == 4)
    }

    @Test("A warm-up stuck on a dead network never holds up the cleanup: it's dropped and the lookup starts fresh")
    func stuck() async throws {
        let wire = Wire(hangs: true)
        let cleanup = try settings(.openRouter, wire)
        let warmup = CleanupWarmup()
        let task = try #require(warmup.start(cleanup))
        for await _ in wire.hung.stream.prefix(3) {}
        warmup.stop()
        await task.value
        #expect(wire.cancelled.withLock { $0 } == 3)
        wire.hangs.withLock { $0 = false }
        _ = try? await cleanup.makeCleanup().clean("ship it", backupAfter: nil)
        #expect(wire.sent.filter { $0.hasPrefix("GET") }.count == 4)
        #expect(wire.sent.contains { $0.hasPrefix("POST") })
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
        wire.resume.continuation.finish()
        await ahead.value
        await #expect(throws: CleanupError.timeout) { try await router.currentRoute("text", for: .cleanup) }
    }

    @Test("Quick taps share one warm-up; a new provider or a later take gets its own")
    func quickTaps() async throws {
        let wire = Wire()
        let cleanup = try settings(.openAI, wire)
        let warmup = CleanupWarmup()
        let now = ContinuousClock.now
        for tap in 0..<20 { await warmup.start(cleanup, now: now + .milliseconds(100 * tap))?.value }
        #expect(wire.sent.count == 1)
        await warmup.start(cleanup, now: now + CleanupWarmup.interval)?.value
        #expect(wire.sent.count == 2)
        try fixture.keys.setKey("fixture", for: "anthropic")
        cleanup.provider = .anthropic
        cleanup.model = CleanupModel.claudeHaiku.id
        await warmup.start(cleanup, now: now + CleanupWarmup.interval)?.value
        #expect(wire.sent.count == 3)
    }

    @Test("Nothing is contacted when cleanup is off, local, or missing its model or key")
    func notUsed() async throws {
        let wire = Wire()
        func expectNothing(_ cleanup: CleanupSettings) async {
            await CleanupWarmup().start(cleanup)?.value
            #expect(wire.sent.isEmpty)
        }
        let cleanup = try settings(.openAI, wire)
        cleanup.enabled = false
        await expectNothing(cleanup)
        cleanup.enabled = true
        cleanup.model = " "
        await expectNothing(cleanup)
        await expectNothing(try settings(.ollama, wire))
        let keyless = try settings(.openAI, wire)
        try fixture.keys.setKey(nil, for: try #require(keyless.account))
        await expectNothing(keyless)
        keyless.use(.onDevice, model: "apple")
        await expectNothing(keyless)
    }

    @Test("A rejected key isn't warmed for")
    func rejected() async throws {
        let wire = Wire()
        let providers = fixture.reopen(http: wire)
        try providers.saveKey("fixture", for: .api(.openAI))
        providers.cleanup.provider = .openAI
        providers.cleanup.model = "text"
        providers.cleanup.enabled = true
        providers.rejectKey(.api(.openAI))
        await CleanupWarmup().start(providers.cleanup)?.value
        #expect(wire.sent.isEmpty)
    }

    @Test("Never for a private take, a practice take or a chat reply, which cleanup skips")
    func takes() async throws {
        let wire = Wire()
        let providers = fixture.reopen(http: wire)
        try providers.saveKey("fixture", for: .api(.openAI))
        providers.cleanup.provider = .openAI
        providers.cleanup.model = "text"
        providers.cleanup.enabled = true
        let folder = TestFolder()
        let session = DictationSession(
            audio: DispatchQueue(label: "test"),
            speechModels: SpeechModels(defaults: fixture.defaults) { _, _ in FixedSpeech(text: "") },
            providers: providers, words: UserWords(folder: folder.url))

        for (field, input) in [(true, false), (false, true)] {
            session.privacy = TakePrivacy(front: nil)
            _ = session.privacy.check(current: nil, passwordField: field, secureInput: { _ in input })
            await session.warmCleanup()?.value
        }
        session.privacy = TakePrivacy(front: nil)
        session.practiceTake = SetupDraft()
        await session.warmCleanup()?.value
        session.practiceTake = nil
        session.chatTake = Chat.Draft().recording(during: UUID())
        await session.warmCleanup()?.value
        #expect(wire.sent.isEmpty)

        session.chatTake = nil
        await session.warmCleanup()?.value
        #expect(wire.sent == ["HEAD api.openai.com/"])
    }
}
