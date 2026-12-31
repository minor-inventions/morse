import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels
@testable import MorseSpeech

extension OpenRouterTests {
    @Test func failedPolicyRefreshInvalidatesEveryModel() async throws {
        let http = SuspendedCatalog(failRefresh: true)
        http.resume.continuation.finish()
        let catalog = OpenRouterCatalog(http: http)
        _ = try await catalog.resolve("vision")
        await #expect(throws: CleanupError.timeout) { try await catalog.models(refresh: true) }
        await #expect(throws: CleanupError.timeout) { try await catalog.resolve("text") }
        await #expect(throws: CleanupError.timeout) { try await catalog.resolve("vision") }
    }

    @Test func publicFailureDoesNotRejectTheKey() async {
        let http = ProviderTestHTTP { _ in (403, "Blocked") }
        await #expect(throws: CleanupError.server(403)) {
            try await OpenRouterCatalog(http: http).resolve("text")
        }
    }

    @Test @MainActor func manualModels() throws {
        let settings = ProviderFixture().providers
        for provider in [ProviderPreset.gemini, .groq] {
            try settings.saveKey("fixture", for: .api(provider))
            #expect(settings.selectCleanup(provider, model: "custom", address: settings.cleanup.address(for: provider)))
            #expect(settings.recommended(from: .api(provider)).first?.id == provider.models.first?.id)
        }
    }
}

/// Hold one catalog response while the policy or the user's choice changes.
private actor SuspendedCatalog: HTTP {
    nonisolated let started = AsyncStream<Void>.makeStream()
    nonisolated let resume = AsyncStream<Void>.makeStream()
    let failRefresh: Bool
    var policies = 0
    var posts = 0

    init(failRefresh: Bool = false) {
        self.failRefresh = failRefresh
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if request.httpMethod == "POST" {
            posts += 1
            return try await ProviderTestHTTP { _ in
                (200, #"{"choices":[{"message":{"content":"Ship it."}}]}"#)
            }.send(request)
        }
        if request.url?.query == "output_modalities=text" {
            started.continuation.finish()
            for await _ in resume.stream {}
        }
        if request.url?.lastPathComponent == "zdr" {
            policies += 1
            if policies > 1 {
                if failRefresh { throw URLError(.timedOut) }
                return try await ProviderTestHTTP { RouterFixture.catalog($0, models: ["text"]) }.send(request)
            }
        }
        return try await ProviderTestHTTP { RouterFixture.catalog($0) }.send(request)
    }
}

extension OpenRouterTests {
    @Test @MainActor func revokedDuringCleanup() async throws {
        let http = SuspendedCatalog()
        let fixture = ProviderFixture()
        let settings = fixture.reopen(http: http)
        try settings.saveKey("fixture", for: .api(.openRouter))
        settings.cleanup.provider = .openRouter
        settings.cleanup.model = "text"
        settings.cleanup.enabled = true
        let cleanup = settings.cleanup.makeCleanup { settings.cleanup.enabled }
        let pending = Task { try await cleanup.clean("ship it") }
        for await _ in http.started.stream {}
        settings.cleanup.enabled = false
        http.resume.continuation.finish()
        await #expect(throws: CancellationError.self) { try await pending.value }
        #expect(await http.posts == 0)
    }

    @Test(arguments: [true, false])
    func discoveryHasItsOwnDeadline(slow: Bool) async throws {
        let http = SuspendedCatalog()
        let clock = ManualClock()
        let cleanup = OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: OpenRouterCatalog.base, model: "text", key: "fixture", http: http)
        let pending = Task { try await cleanup.clean("ship it", backupAfter: .seconds(1), sleeper: clock) }
        for await _ in http.started.stream {}
        try await clock.waitForTimers()
        #expect(clock.waiting == 1)
        if slow {
            clock.advance(by: .milliseconds(500))
            await #expect(throws: CleanupError.timeout) { try await pending.value }
            http.resume.continuation.finish()
            #expect(await http.posts == 0)
            return
        }
        clock.advance(by: .milliseconds(200))
        http.resume.continuation.finish()
        let (text, run) = try await pending.value
        #expect(text == "Ship it." && run.backup == .notSent)
        #expect(await http.posts == 1)
    }
}

extension OpenRouterTests {
    @Test func aPreparedTakeCannotRestartDiscovery() async throws {
        let http = SuspendedCatalog(failRefresh: true)
        let client = OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: OpenRouterCatalog.base, model: "text", key: "fixture", http: http)
        http.resume.continuation.finish()
        let prepared = try await client.preparedForCleanup(sleeper: ManualClock())
        await #expect(throws: CleanupError.timeout) {
            try await client.router.models(refresh: true)
        }
        await #expect(throws: CleanupError.timeout) { try await prepared.clean("ship it") }
        #expect(await http.policies == 2)
        #expect(await http.posts == 0)
    }
}
