import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels
@testable import MorseSpeech

enum RouterFixture {
    static func catalog(_ request: URLRequest, models: [String] = ["vision", "text", "judge"]) -> (Int, String) {
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let rows = models.map { id in
            if request.url?.lastPathComponent == "zdr" {
                return #"{"model_id":"\#(id)","tag":"safe","safety_retention":false}"#
            }
            let images = id == "text" ? "" : #","image""#
            let output = id == "judge" ? "decisions" : "text"
            let path = id == "judge" ? "decisions" : "chat/completions"
            return """
                {"id":"\(id)","name":"\(id)","endpoints":["/api/v1/\(path)"],
                 "architecture":{"input_modalities":["text"\(images)],"output_modalities":["\(output)"]},
                 "supported_parameters":["reasoning"],"reasoning":{"supported_efforts":["low","high","new"]}}
                """
        }
        return (200, #"{"data":[\#(rows.joined(separator: ","))]}"#)
    }

    static func body(_ request: URLRequest) throws -> [String: Any] {
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        let json = try #require(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        let route = try #require(json["provider"] as? [String: Any])
        #expect(route["only"] as? [String] == ["safe"])
        #expect(route["zdr"] as? Bool == true)
        #expect(route["allow_fallbacks"] as? Bool == false)
        return json
    }
}

@Suite struct OpenRouterTests {
    @Test @MainActor func sharedAccount() async throws {
        let fixture = ProviderFixture()
        let item = ProviderItem.api(.openRouter)
        let http = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            let body = try RouterFixture.body(request)
            #expect(body["model"] as? String == "vision")
            #expect((body["messages"] as? [Any])?.count == 2)
            return (
                200,
                """
                data: {"choices":[{"delta":{"reasoning":"ignore"}}]}
                data: {"choices":[{"delta":{"content":"OK"},"finish_reason":"stop"}]}
                """
            )
        }
        let settings = fixture.reopen(http: http)
        try settings.saveKey("fixture", for: item)
        #expect(!settings.cleanup.enabled)
        try await settings.load(.openRouter)
        #expect(settings.options(item, for: .cleanup).map(\.id) == ["vision", "text"])
        #expect(
            !settings.selectCleanup(.openRouter, model: "judge", address: settings.cleanup.address(for: .openRouter)))
        let address = settings.cleanup.address(for: .openRouter)
        #expect(settings.selectCleanup(.openRouter, model: "vision", address: address))
        let restored = fixture.reopen(http: http)
        #expect(restored.cleanup.provider == .openRouter && restored.cleanup.model == "vision")
        #expect(try await #require(restored.cleanup.forDictation).clean("sample") == "OK")
        try restored.saveKey(nil, for: item)
        await #expect(throws: CleanupError.noKey) {
            try await #require(restored.cleanup.forDictation).clean("sample")
        }
    }
}

extension OpenRouterTests {
    @Test func noRoute() async throws {
        let http = ProviderTestHTTP { request in
            #expect(request.httpMethod == "GET")
            if request.url?.lastPathComponent == "zdr" {
                return (
                    200,
                    """
                    {"data":[{"model_id":"vision","tag":"test","safety_retention":false},
                             {"model_id":"vision","tag":"test/region","safety_retention":true},
                             {"model_id":"judge","tag":"unknown"}]}
                    """
                )
            }
            return RouterFixture.catalog(request)
        }
        let catalog = OpenRouterCatalog(http: http)
        #expect(try await catalog.models().isEmpty)
        await #expect(throws: CleanupError.noZeroRetention) { try await catalog.resolve("vision") }
    }
}

extension OpenRouterTests {
    @Test @MainActor func eligibility() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { RouterFixture.catalog($0) })
        let item = ProviderItem.api(.openRouter)
        let address = settings.cleanup.address(for: .openRouter)
        try settings.saveKey("fixture", for: item)
        // Nothing can be picked before the list with zero retention loads.
        #expect(!settings.selectCleanup(.openRouter, model: "vision", address: address))
        try await settings.load(.openRouter)
        #expect(settings.recommended(from: item).isEmpty)
        #expect(settings.selectCleanup(.openRouter, model: "text", address: address))
        settings.rejectKey(item)
        #expect(settings.options(item, for: .cleanup).isEmpty)
        #expect(!settings.canUse(.openRouter) && settings.cleanup.model == "text")
        try settings.saveKey("updated", for: item)
        #expect(settings.canUse(.openRouter) && settings.cleanup.model == "text")
        try await settings.load(.openRouter) { [.init(id: "text", name: "Text")] }
        #expect(settings.cleanup.model == "text")
        #expect(!settings.selectCleanup(.openRouter, model: "vision", address: address))
        try await settings.load(.openRouter) { [.init(id: "vision", name: "Vision")] }
        #expect(settings.cleanup.model.isEmpty)
    }

    @Test @MainActor func staleCatalogNeverSendsContent() async throws {
        let fixture = ProviderFixture()
        let http = ProviderTestHTTP { request in
            #expect(request.httpMethod == "GET")
            return RouterFixture.catalog(request, models: ["text"])
        }
        let settings = fixture.reopen(http: http)
        try settings.saveKey("fixture", for: .api(.openRouter))
        try await settings.load(.openRouter) { [.init(id: "vision", name: "Vision")] }
        let address = settings.cleanup.address(for: .openRouter)
        #expect(settings.selectCleanup(.openRouter, model: "vision", address: address))
        let cleanup = try #require(fixture.reopen(http: http).cleanup.forDictation)
        await #expect(throws: CleanupError.noZeroRetention) { try await cleanup.clean("sample") }
    }
}

private actor CatalogRequests: HTTP {
    var counts: [String: Int] = [:]
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let resource = request.url?.query ?? "routes"
        counts[resource, default: 0] += 1
        return try await ProviderTestHTTP { RouterFixture.catalog($0) }.send(request)
    }
}

extension OpenRouterTests {
    @Test func oneLookupForEveryone() async throws {
        let http = CatalogRequests()
        let catalog = OpenRouterCatalog(http: http)
        async let first = catalog.resolve("text")
        async let second = catalog.resolve("vision")
        let pair = try await (first, second)
        #expect(pair.0.id == "text" && pair.1.id == "vision")
        #expect(await http.counts == ["routes": 1, "output_modalities=text": 1])
        await #expect(throws: CleanupError.noZeroRetention) { try await catalog.resolve("judge") }
        #expect(await http.counts == ["routes": 1, "output_modalities=text": 1])
    }
}

extension OpenRouterTests {
    @Test func cancelledLookupReleasesTheCaller() async throws {
        struct Delayed: HTTP {
            let started = AsyncStream<Void>.makeStream()
            let gate = AsyncStream<Void>.makeStream()

            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                if request.url?.lastPathComponent == "zdr" {
                    started.continuation.finish()
                    for await _ in gate.stream {}
                }
                return try await ProviderTestHTTP { RouterFixture.catalog($0) }.send(request)
            }
        }
        let http = Delayed()
        let catalog = OpenRouterCatalog(http: http)
        let cancelled = Task { try await catalog.resolve("text") }
        for await _ in http.started.stream {}
        cancelled.cancel()
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        http.gate.continuation.finish()
        #expect(try await catalog.resolve("vision").id == "vision")
    }
}

extension OpenRouterTests {
    @Test func routerForbiddenIsNotBadKey() async {
        let provider = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            return (403, "{}")
        }
        let cleanup = OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: OpenRouterCatalog.base, model: "text", key: "fixture", http: provider)
        await #expect(throws: CleanupError.refused) { try await cleanup.clean("sample") }
    }

    @Test(arguments: ["eu.openrouter.ai", "us.openrouter.ai"])
    func regionalIngress(_ host: String) async throws {
        let provider = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            #expect(request.url?.host() == host)
            _ = try RouterFixture.body(request)
            return (200, #"{"choices":[{"message":{"content":"ok"}}]}"#)
        }
        let cleanup = OpenAICompatibleCleanup(
            baseURL: URL(string: "https://" + host + "/api/v1")!, model: "text", key: "fixture", http: provider)
        _ = try await cleanup.clean("sample")
    }

    @Test(arguments: [
        #"data: {"choices":[{"delta":{},"finish_reason":"content_filter"}]}"#,
        #"{"choices":[{"finish_reason":"content_filter","message":{"refusal":"blocked"}}]}"#,
    ])
    func contentFilterStops(_ input: String) async throws {
        let provider = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            return (200, input)
        }
        let cleanup = OpenAICompatibleCleanup(
            provider: .openRouter, baseURL: OpenRouterCatalog.base, model: "text", key: "fixture", http: provider)
        await #expect(throws: CleanupError.refused) { try await cleanup.clean("sample") }
    }
}
