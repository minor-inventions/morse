import Foundation
import Testing

@testable import MorseChatGPT
@testable import MorseModels

@MainActor @Suite struct ThinkingEffortTests {
    private let fixture = ProviderFixture()
    private let luna = ModelSelection(connection: .openAI, modelID: CleanupModel.gptLuna.id)
    private let claude = ModelSelection(connection: .anthropic, modelID: CleanupModel.claudeHaiku.id)

    @Test("Effort belongs to a model on one connection and survives a relaunch and pause")
    func preferences() throws {
        let settings = fixture.providers.assistant
        try fixture.providers.saveKey("fixture", for: .api(.openAI))
        try #require(fixture.providers.select(luna))
        #expect(settings.effort(for: luna) == nil)
        settings.setEffort(.high, for: luna)
        settings.pause()
        let reopened = fixture.reopen()
        let saved = try #require(reopened.assistant.pausedSelection)
        try #require(reopened.select(saved))
        #expect(reopened.assistant.effort(for: luna) == .high)
        #expect(reopened.assistant.effort(for: .init(connection: .openAI, modelID: CleanupModel.gptTerra.id)) == nil)
        let plan = ModelSelection(connection: .chatGPT(UUID()), modelID: luna.modelID)
        #expect(reopened.assistant.effort(for: plan) == nil)
        reopened.assistant.setEffort(.low, for: plan)
        #expect(reopened.assistant.effort(for: .init(connection: .chatGPT(UUID()), modelID: luna.modelID)) == nil)
        reopened.assistant.setEffort(nil, for: luna)
        #expect(fixture.reopen().assistant.effort(for: luna) == nil)
    }

    @Test("An existing planner keeps the original effort, and Default restores the original request")
    func requests() throws {
        let providers = fixture.providers
        try providers.saveKey("fixture", for: .api(.openAI))
        try #require(providers.select(luna))
        let settings = providers.assistant
        settings.setEffort(.high, for: luna)
        let request = try #require(try settings.makePlanner() as? ResponsesPlanner)
        settings.setEffort(nil, for: luna)
        let turn = PlannerTurn(instructions: "Test", text: "Example", frame: nil)
        func effort(_ planner: ResponsesPlanner) throws -> String? {
            let data = try #require(try planner.request(turn, token: "fixture").httpBody)
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            return (json["reasoning"] as? [String: String])?["effort"]
        }
        #expect(try effort(request) == "high")
        let standard = try #require(try settings.makePlanner() as? ResponsesPlanner)
        #expect(try effort(standard) == "none")
        let plan = ModelSelection(connection: .chatGPT(UUID()), modelID: luna.modelID)
        let planned = try #require(try settings.providers.planner(for: plan, effort: .medium) as? ResponsesPlanner)
        #expect(try effort(planned) == "medium")
        let defaultPlan = try #require(try settings.providers.planner(for: plan) as? ResponsesPlanner)
        #expect(try effort(defaultPlan) == nil)
        let unknown = ModelSelection(connection: .openAI, modelID: "custom")
        let other = try #require(try settings.providers.planner(for: unknown, effort: .high) as? ResponsesPlanner)
        #expect(unknown.supportedEfforts.isEmpty)
        #expect(try effort(other) == nil)
    }

    @Test("Terra defaults to Low on ChatGPT and OpenAI while preserving explicit None")
    func terraDefault() async throws {
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(http: ProviderTestHTTP { try auth.respond($0) })
        let providers = settings.assistant.providers
        let account = try await providers.chatGPT.complete(auth.attempt, callback: auth.callback, returning: nil)
        let terra = ModelSelection(connection: .chatGPT(account.id), modelID: CleanupModel.gptTerra.id)
        try await settings.load(terra.connection) { [.init(id: terra.modelID, name: "Terra")] }
        try #require(settings.select(terra))
        func sent(_ planner: any Planner) throws -> String? {
            let plan = try #require(planner as? ResponsesPlanner)
            let turn = PlannerTurn(instructions: "test", text: "test", frame: nil)
            let data = try #require(try plan.request(turn, token: "test").httpBody)
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            return (json["reasoning"] as? [String: String])?["effort"]
        }
        #expect(try sent(settings.assistant.makePlanner()) == "low")
        #expect(try sent(providers.planner(chatGPT: account.id, model: terra.modelID, renew: false)) == "low")
        settings.assistant.setEffort(ThinkingEffort.none, for: terra)
        let reopened = fixture.reopen().assistant
        #expect(try sent(reopened.makePlanner()) == "none")
        reopened.setEffort(nil, for: terra)
        #expect(try sent(reopened.makePlanner()) == "low")

        try settings.saveKey("fixture", for: .api(.openAI))
        let api = ModelSelection(connection: .openAI, modelID: terra.modelID)
        try #require(settings.select(api))
        #expect(try sent(settings.assistant.makePlanner()) == "low")
        #expect(try sent(Planners.openAI(model: api.modelID, key: "fixture")) == "low")
        settings.assistant.setEffort(ThinkingEffort.none, for: api)
        #expect(try sent(settings.assistant.makePlanner()) == "none")
        settings.assistant.setEffort(nil, for: api)
        #expect(try sent(settings.assistant.makePlanner()) == "low")
        #expect(CleanupModel.gptTerra.reasoningEffort == "none")
    }

    @Test("Only the supported levels are offered and sent")
    func capabilities() throws {
        let account = UUID()
        let sol = ModelSelection(connection: .chatGPT(account), modelID: "gpt-6.1-sol")
        let terra = ModelSelection(connection: .chatGPT(account), modelID: CleanupModel.gptTerra.id)
        let levels: [ThinkingEffort] = [.low, .medium, .high, .xhigh, .max]
        for source in [ProviderConnection.openAI, .chatGPT(account)] {
            for id in ["gpt-6-luna", "gpt-6.1-terra"] {
                #expect(ModelSelection(connection: source, modelID: id).supportedEfforts == [.none] + levels)
            }
            for id in ["gpt-6.1-sol", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.3-astra"] {
                #expect(ModelSelection(connection: source, modelID: id).supportedEfforts == levels)
            }
        }
        for id in ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"] {
            #expect(ModelSelection(connection: .anthropic, modelID: id).supportedEfforts == levels)
        }
        let providers = fixture.providers.assistant.providers
        let plan = try #require(try providers.planner(for: sol, effort: ThinkingEffort.none) as? ResponsesPlanner)
        #expect(plan.effort == nil)
        let noThinking = try #require(
            try providers.planner(for: terra, effort: ThinkingEffort.none) as? ResponsesPlanner)
        #expect(noThinking.effort == ThinkingEffort.none)
    }

    @Test("Claude uses output_config and rejects None")
    func anthropic() throws {
        let providers = fixture.providers
        try providers.saveKey("fixture", for: .api(.anthropic))
        try #require(providers.select(claude))
        let settings = providers.assistant
        settings.setEffort(.high, for: claude)
        settings.setEffort(ThinkingEffort.none, for: claude)
        let planner = try #require(try settings.makePlanner() as? AnthropicPlanner)
        let body = planner.body(PlannerTurn(instructions: "Test", text: "Example", frame: nil))
        #expect((body["output_config"] as? [String: String])?["effort"] == "high")
        #expect(body["max_tokens"] as? Int == 8192)
        #expect(body["thinking"] == nil)
        #expect(body["reasoning"] == nil)
    }

    @Test("Higher effort leaves time and token space for thinking without changing Default")
    func limits() throws {
        let providers = fixture.providers
        try providers.saveKey("fixture", for: .api(.openAI))
        try providers.saveKey("fixture", for: .api(.anthropic))
        let models = providers.assistant.providers
        let plan = ModelSelection(connection: .chatGPT(UUID()), modelID: luna.modelID)
        let turn = PlannerTurn(instructions: "Test", text: "Example", frame: nil)
        let cases: [(ThinkingEffort?, TimeInterval, Int)] = [
            (nil, 30, 1024), (.low, 30, 8192), (.medium, 30, 8192),
            (.high, 120, 8192), (.xhigh, 120, 65_536), (.max, 120, 65_536),
        ]
        for (effort, timeout, limit) in cases {
            for choice in [luna, plan] {
                let planner = try #require(try models.planner(for: choice, effort: effort) as? ResponsesPlanner)
                let request = try planner.request(turn, token: "fixture")
                #expect(request.timeoutInterval == timeout)
            }
            let planner = try #require(try models.planner(for: claude, effort: effort) as? AnthropicPlanner)
            #expect(planner.body(turn)["max_tokens"] as? Int == limit)
        }
    }
}
