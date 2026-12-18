import Foundation
import Testing

@testable import MorseDecide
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
            #expect((body["reasoning"] as? [String: String])?["effort"] == "high")
            let messages = try #require(body["messages"] as? [[String: Any]])
            #expect(messages.count == 3)
            let content = try #require(messages[1]["content"] as? [[String: Any]])
            #expect((content.last?["image_url"] as? [String: String])?["url"] == "data:image/jpeg;base64,AQ==")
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
        #expect(!settings.assistant.isOn && !settings.cleanup.enabled)
        try await settings.load(.openRouter)
        #expect(settings.assistantOptions(item).map(\.modelID) == ["vision"])
        #expect(settings.options(item, for: .cleanup).map(\.id) == ["vision", "text"])
        #expect(!settings.select(.init(connection: .openRouter, modelID: "text")))
        #expect(
            !settings.selectCleanup(.openRouter, model: "judge", address: settings.cleanup.address(for: .openRouter)))
        let choice = try #require(settings.assistantOptions(item).first)
        #expect(settings.select(choice))
        settings.assistant.setEffort(.high, for: choice)
        let restored = fixture.reopen(http: http)
        #expect(restored.assistant.selection == choice)
        #expect(fixture.defaults.string(forKey: "assistantBrain") == "openRouter")
        #expect(!restored.cleanup.enabled)
        let planner = try restored.assistant.makePlanner()
        var reply = ""
        for try await piece in planner.plan(
            .init(instructions: "test", text: "sample", frame: Data([1]), corrections: ["next"]))
        { reply += piece }
        #expect(reply == "OK")
        try restored.saveKey(nil, for: item)
        #expect(throws: AssistantError.self) { try restored.assistant.makePlanner() }
    }
}

extension OpenRouterTests {
    @Test func judge() async throws {
        let http = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            #expect(request.url?.path == "/api/v1/decisions")
            let body = try RouterFixture.body(request)
            let state = try #require(body["state"] as? [[String: Any]])
            #expect((state.last?["image_url"] as? [String: String])?["url"] == "data:image/png;base64,AQ==")
            let questions = try #require(body["questions"] as? [String: [String: Any]])
            #expect(questions["done"]?["type"] as? String == "noul")
            #expect((questions["risk"]?["criteria"] as? [String])?.count == 5)
            #expect((questions["target"]?["criteria"] as? [String: String])?["A"] == "A")
            return (
                200,
                """
                {"answers":{"risk":{"type":"score","score":3.2,"probabilities":{"0":0,"1":0,"2":0,"3":0.8,"4":0.2}},
                 "target":{"type":"choice","choice":"B"},"done":{"type":"noul","noul":0.94}}}
                """
            )
        }
        let model = OpenRouterDecisions(model: "judge", key: "fixture", transport: DecisionsTransport(http: http))
        let answers = try await model.decide(
            [.predicate("done", "Finished?"), .target(["A", "B"]), .risk],
            in: DecisionContext(
                text: "sample", images: [.init(data: Data([1]), type: "image/png")], state: .bool(false)))
        #expect(answers.map(\.name) == ["done", "target", "risk"])
        #expect(answers[0].yes == true)
        #expect(answers[1].choice == "B")
        #expect(answers[2].level == 3)
    }

    @Test(arguments: [
        #"{"type":"score","score":false}"#, #"{"type":"score","score":5}"#,
        #"{"type":"choice","choice":"low"}"#, #"{"type":"refusal"}"#,
        #"{"type":"score","score":1,"probabilities":{"bad":1}}"#,
    ])
    func invalid(_ row: String) async throws {
        let model = OpenRouterDecisions(
            model: "judge", key: "fixture",
            transport: DecisionsTransport(
                http: ProviderTestHTTP { request in
                    if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
                    return (200, #"{"answers":{"risk":\#(row)}}"#)
                }))
        let result = try await model.decide([.risk], in: DecisionContext())
        #expect(!result[0].isAnswered)
    }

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
        await #expect(throws: CleanupError.noZeroRetention) { try await catalog.resolve("vision", for: .assistant) }
        let model = OpenRouterDecisions(model: "judge", key: "fixture", transport: DecisionsTransport(http: http))
        let result = await Decisions(model: model).decide([.risk], in: DecisionContext())
        #expect(!result[0].isAnswered)
    }
}

extension OpenRouterTests {
    @Test @MainActor func eligibilityAcrossFeatures() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { RouterFixture.catalog($0) })
        let item = ProviderItem.api(.openRouter)
        let address = settings.cleanup.address(for: .openRouter)
        try settings.saveKey("fixture", for: item)
        try settings.saveKey("other", for: .api(.openAI))
        #expect(!settings.select(.init(connection: .openRouter, modelID: "vision")))
        #expect(settings.select(.init(connection: .openAI, modelID: "manual")))
        try await settings.load(.openRouter)
        let vision = try #require(settings.assistantOptions(item).first)
        #expect(vision.supportedEfforts == [.low, .high])
        try await settings.load(.openRouter, for: .decisions)
        #expect(settings.models(.openRouter, for: .decisions).map(\.id) == ["judge"])
        #expect(settings.recommended(from: item).isEmpty)
        #expect(settings.selectCleanup(.openRouter, model: "text", address: address))
        let revision = settings.assistant.selectionRevision
        #expect(!settings.quickSwitch(.init(connection: .openRouter, modelID: "text"), revision: revision, busy: false))
        #expect(settings.quickSwitch(vision, revision: revision, busy: false))
        #expect(settings.cleanup.model == "text")
        #expect(DecisionModel.saved(in: fixture.defaults) == .off)
        fixture.defaults.set("openRouter", forKey: DecisionModel.key)
        fixture.defaults.set("judge", forKey: DecisionModel.routerKey)
        #expect(DecisionModel.saved(in: fixture.defaults) == .openRouter)
        #expect(DecisionModel.savedDecider(in: fixture.defaults, providers: settings)?.name == "openrouter:judge")
        settings.rejectKey(item)
        #expect(settings.assistantOptions(item).isEmpty)
        #expect(throws: AssistantError.self) { try settings.assistant.makePlanner() }
        let missing = DecisionModel.savedDecider(in: fixture.defaults, providers: settings)
        let checks = await Decisions(model: missing).decide([.risk], in: DecisionContext())
        #expect(checks.first?.value == .unanswered(.failed))
        #expect(settings.canUse(.openAI))
        try settings.saveKey("updated", for: item)
        #expect(settings.assistant.selection == vision)
        #expect(settings.cleanup.model == "text")
        try await settings.load(.openRouter) { [.init(id: "text", name: "Text", operations: [.cleanup])] }
        #expect(settings.assistant.selection == nil)
        #expect(!settings.select(vision))
        #expect(settings.cleanup.model == "text")
        #expect(!settings.assistant.isOn)
    }

    @Test @MainActor func unavailableAdapter() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers
        for provider in [CleanupProvider.ollama, .lmStudio, .other, .gemini, .groq] {
            let item = ProviderItem.api(provider)
            #expect(!item.supports(.assistant) && !item.supportsModel(.decisions))
            let pick = ModelSelection(connection: .api(provider), modelID: "manual")
            #expect(!settings.select(pick))
            #expect(throws: AssistantError.badModel) { try settings.assistant.providers.planner(for: pick) }
        }
        fixture.defaults.set("cloud", forKey: "assistantBrain")
        fixture.defaults.set("unknown", forKey: "assistantCloud")
        #expect(!fixture.reopen().assistant.isOn)
    }

    @Test(arguments: [
        "[DONE]", "garbage", #"{"error":{"message":"fixture"}}"#,
        #"{"choices":[{"delta":{"content":"partial"},"finish_reason":"error"}]}"#,
        #"{"choices":[{"delta":{"content":"partial"},"finish_reason":"length"}]}"#,
    ])
    func cutOff(_ chunk: String) async {
        let http = ProviderTestHTTP { request in
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            return (200, "data: " + chunk)
        }
        let planner = OpenRouterPlanner(
            model: "vision", key: "fixture", http: http, catalog: OpenRouterCatalog(http: http), effort: nil)
        await #expect(throws: AssistantError.cutOff) {
            for try await _ in planner.plan(.init(instructions: "test", text: "sample", frame: nil)) {
                Issue.record("Executed a broken command")
            }
        }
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
        #expect(settings.select(.init(connection: .openRouter, modelID: "vision")))
        let restored = fixture.reopen(http: http)
        let planner = try restored.assistant.makePlanner()
        do {
            for try await _ in planner.plan(.init(instructions: "test", text: "sample", frame: Data([1]))) {}
            Issue.record("Expected a missing route")
        } catch is AssistantError {}
    }
}

private actor CatalogRequests: HTTP {
    var counts: [String: Int] = [:]
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let resource = request.url?.query ?? "routes"
        counts[resource, default: 0] += 1
        if resource == "output_modalities=decisions" { throw URLError(.timedOut) }
        return try await ProviderTestHTTP { RouterFixture.catalog($0) }.send(request)
    }
}

extension OpenRouterTests {
    @Test func independentCatalogs() async throws {
        let http = CatalogRequests()
        let catalog = OpenRouterCatalog(http: http)
        async let cleanup = catalog.resolve("text", for: .cleanup)
        async let planner = catalog.resolve("vision", for: .assistant)
        let pair = try await (cleanup, planner)
        #expect(pair.0.id == "text" && pair.1.id == "vision")
        #expect(await http.counts == ["routes": 1, "output_modalities=text": 1])
        await #expect(throws: CleanupError.timeout) { try await catalog.resolve("judge", for: .decisions) }
        _ = try await catalog.resolve("text", for: .cleanup)
        #expect(await http.counts == ["routes": 1, "output_modalities=text": 1, "output_modalities=decisions": 1])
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
        let cancelled = Task { try await catalog.resolve("text", for: .cleanup) }
        for await _ in http.started.stream {}
        cancelled.cancel()
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        http.gate.continuation.finish()
        #expect(try await catalog.resolve("vision", for: .assistant).id == "vision")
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
        let planner = OpenRouterPlanner(
            model: "vision", key: "fixture", http: provider, catalog: OpenRouterCatalog(http: provider), effort: nil)
        await #expect(throws: AssistantError.refused) {
            for try await _ in planner.plan(.init(instructions: "sample", text: "sample", frame: nil)) {}
        }
        let judge = OpenRouterDecisions(model: "judge", key: "fixture", transport: DecisionsTransport(http: provider))
        await #expect(throws: DecisionFailure.failed) { try await judge.decide([.risk], in: .init()) }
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
        let planner = OpenRouterPlanner(
            model: "vision", key: "fixture", http: provider, catalog: OpenRouterCatalog(http: provider), effort: nil)
        await #expect(throws: AssistantError.refused) {
            for try await _ in planner.plan(.init(instructions: "sample", text: "sample", frame: Data([1]))) {}
        }
    }
    @Test @MainActor func effortRefreshDoesNotInterruptTheSession() async throws {
        let fixture = ProviderFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { RouterFixture.catalog($0) })
        let item = ProviderItem.api(.openRouter)
        try settings.saveKey("fixture", for: item)
        try await settings.load(.openRouter)
        let choice = try #require(settings.assistantOptions(item).first)
        #expect(settings.select(choice))
        let revision = settings.assistant.selectionRevision
        settings.assistant.onSelectionChange = { _ in Issue.record("Stopped a running task") }
        try await settings.load(.openRouter) { [.init(id: "vision", name: "Vision", efforts: [.low])] }
        #expect(settings.assistant.selection?.supportedEfforts == [.low])
        #expect(settings.assistant.selectionRevision == revision)
    }
}
