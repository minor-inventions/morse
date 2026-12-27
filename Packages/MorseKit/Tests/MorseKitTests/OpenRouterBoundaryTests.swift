import Foundation
import Testing

@testable import MorseDecide
@testable import MorseDictation
@testable import MorseModels
@testable import MorseSpeech

extension OpenRouterTests {
    @Test func failedPolicyRefreshInvalidatesEveryOperation() async throws {
        let http = SuspendedCatalog("decisions", failRefresh: true)
        http.resume.continuation.finish()
        let catalog = OpenRouterCatalog(http: http)
        _ = try await catalog.resolve("vision", for: .assistant)
        await #expect(throws: CleanupError.timeout) { try await catalog.models(for: .decisions, refresh: true) }
        await #expect(throws: CleanupError.timeout) { try await catalog.resolve("text", for: .cleanup) }
        await #expect(throws: CleanupError.timeout) { try await catalog.resolve("vision", for: .assistant) }
    }

    @Test func unsupportedImageNeverBecomesATextOnlyDecision() async throws {
        let http = ProviderTestHTTP { request in
            #expect(request.httpMethod == "GET")
            return RouterFixture.catalog(request)
        }
        let model = OpenRouterDecisions(model: "judge", key: "fixture", transport: DecisionsTransport(http: http))
        let context = DecisionContext(images: [.init(data: Data([1]), type: "image/unknown")])
        let result = await Decisions(model: model).decide([.risk], in: context)
        #expect(!result[0].isAnswered)
    }

    @Test func publicFailureDoesNotRejectTheKey() async {
        let http = ProviderTestHTTP { _ in (403, "Blocked") }
        await #expect(throws: CleanupError.server(403)) {
            try await OpenRouterCatalog(http: http).resolve("text", for: .cleanup)
        }
    }

    @Test(arguments: [
        #"data: {"choices":[{"delta":{"content":123}}]}"#,
        #"data: {"choices":[{"index":1,"delta":{"content":""}}]}"#,
        #"data: {"choices":[{"finish_reason":false,"delta":{}}]}"#,
        "broken data",
    ])
    func malformedDeltaNeverJoinsTwoCommandFragments(_ middle: String) async throws {
        let http = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            return (
                200,
                """
                data: {"choices":[{"index":0,"delta":{"content":"cli"}}]}
                \(middle)
                data: {"choices":[{"delta":{"content":"ck 1"},"finish_reason":"stop"}]}
                """
            )
        }
        let planner = OpenRouterPlanner(
            model: "vision", key: "fixture", http: http,
            catalog: OpenRouterCatalog(http: http), effort: nil)
        await #expect(throws: AssistantError.cutOff) {
            var reply = ""
            for try await part in planner.plan(.init(instructions: "sample", text: "test", frame: nil)) {
                reply += part
                #expect(reply == "cli")
            }
            Issue.record("The stream finished instead of rejecting the malformed event")
        }
    }
    @Test @MainActor func fixedAdaptersBelongToOneDestination() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        for provider in ProviderPreset.all {
            let source = ProviderConnection.api(provider)
            if let cloud = provider.assistant {
                #expect(source.item.supportsModel(.assistant))
                #expect(settings.connection(source.item) == source)
                #expect(cloud.preset == provider)
                #expect(provider.keyAccount != nil && !provider.editableAddress)
            }
            if let api = provider.decisions {
                #expect(DecisionModel(rawValue: api.rawValue)?.provider == provider)
                #expect(provider.keyAccount != nil && !provider.editableAddress)
            }
        }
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
    let resource: String
    let failRefresh: Bool
    var policies = 0
    var posts = 0

    init(_ resource: String, failRefresh: Bool = false) {
        self.resource = "output_modalities=" + resource
        self.failRefresh = failRefresh
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if request.httpMethod == "POST" {
            posts += 1
            return try await ProviderTestHTTP { _ in
                (200, #"{"choices":[{"message":{"content":"Ship it."}}]}"#)
            }.send(request)
        }
        if request.url?.query == resource {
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
    @Test(arguments: [true, false])
    func overlappingRefresh(fails: Bool) async throws {
        let http = SuspendedCatalog("decisions", failRefresh: fails)
        let transport = DecisionsTransport(http: http)
        _ = try await transport.router.resolve("text", for: .cleanup)
        let judge = OpenRouterDecisions(model: "judge", key: "fixture", transport: transport)
        // Keep the deadline from racing the policy refresh while discovery is suspended.
        let gate = Decisions(model: judge, clock: ManualClock())
        let pending = Task { await gate.decide([.risk], in: DecisionContext()) }
        for await _ in http.started.stream {}
        if fails {
            await #expect(throws: CleanupError.timeout) { try await transport.router.models(refresh: true) }
        } else {
            _ = try await transport.router.models(refresh: true)
        }
        http.resume.continuation.finish()
        #expect(await pending.value.first?.value == .unanswered(.failed))
        #expect(await http.posts == 0)
    }

    @Test @MainActor func revokedDuringCleanup() async throws {
        let http = SuspendedCatalog("text")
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

    @Test @MainActor func revokedWhileJudging() async throws {
        let http = SuspendedCatalog("decisions")
        let fixture = ProviderFixture()
        let settings = fixture.reopen(http: http)
        try settings.saveKey("fixture", for: .api(.openRouter))
        try settings.saveKey("other", for: .api(.anthropic))
        #expect(settings.select(.init(connection: .anthropic, modelID: "planner")))
        fixture.defaults.set("openRouter", forKey: DecisionModel.key)
        fixture.defaults.set("judge", forKey: DecisionModel.routerKey)
        // Hold the deadline while the catalog is suspended so revocation decides the result.
        let judge = DecisionModel.savedDecider(in: fixture.defaults, providers: settings)
        let gate = Decisions(model: judge, clock: ManualClock())
        let pending = Task { await gate.decide([.risk], in: DecisionContext()) }
        for await _ in http.started.stream {}
        try settings.saveKey("updated", for: .api(.openRouter))
        http.resume.continuation.finish()
        #expect(await pending.value.first?.value == .unanswered(.failed))
        let next = await gate.decide([.risk], in: DecisionContext())
        #expect(next.first?.value == .unanswered(.failed))
        #expect(await http.posts == 0)
    }

    @Test(arguments: [true, false])
    func discoveryHasItsOwnDeadline(slow: Bool) async throws {
        let http = SuspendedCatalog("text")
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
        let http = SuspendedCatalog("decisions", failRefresh: true)
        let client = OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: OpenRouterCatalog.base, model: "text", key: "fixture", http: http)
        let prepared = try await client.preparedForCleanup(sleeper: ManualClock())
        http.resume.continuation.finish()
        await #expect(throws: CleanupError.timeout) {
            try await client.router.models(for: .decisions, refresh: true)
        }
        await #expect(throws: CleanupError.timeout) { try await prepared.clean("ship it") }
        #expect(await http.policies == 2)
        #expect(await http.posts == 0)
    }
}
