import Foundation
import Testing

@testable import MorseModels

@Suite struct ProviderTests {
    private let test = ProviderFixture()

    @Test("Concurrent jobs send only their own model, key and question to the chosen provider")
    func concurrentJobs() async throws {
        let keys = ProviderTestKeys()
        try keys.setKey("draft-key", for: "openai-compatible:api.openai.com")
        try keys.setKey("review-key", for: "anthropic")
        let providers = ModelProviders(
            keys: keys,
            http: ProviderTestHTTP { request in
                let data = try #require(request.httpBody)
                let text = String(decoding: data, as: UTF8.self)
                let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                let bearer = request.value(forHTTPHeaderField: "Authorization")
                let apiKey = request.value(forHTTPHeaderField: "x-api-key")
                switch request.url?.host {
                case "api.openai.com":
                    #expect(bearer == "Bearer draft-key" && apiKey == nil)
                    #expect(body["model"] as? String == "writer")
                    #expect(text.contains("draft-only") && !text.contains("review-only"))
                    return (
                        200,
                        """
                        data: {"type":"response.output_text.delta","delta":"Draft."}
                        data: {"type":"response.completed"}
                        """
                    )
                case "api.anthropic.com":
                    #expect(bearer == nil && apiKey == "review-key")
                    #expect(body["model"] as? String == "critic")
                    #expect(text.contains("review-only") && !text.contains("draft-only"))
                    return (
                        200,
                        """
                        data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Review."}}
                        data: {"type":"message_stop"}
                        """
                    )
                default: throw URLError(.badURL)
                }
            })
        let draft = try providers.planner(for: ModelSelection(connection: .openAI, modelID: "writer"))
        let review = try providers.planner(for: ModelSelection(connection: .anthropic, modelID: "critic"))
        async let first = draft.plan(PlannerTurn(instructions: "", text: "draft-only", frame: nil)).reduce("", +)
        async let second = review.plan(PlannerTurn(instructions: "", text: "review-only", frame: nil)).reduce("", +)
        let replies = try await [first, second]
        #expect(replies == ["Draft.", "Review."])
    }

    @Test("Two jobs can resolve different models without changing the assistant or carrying a key in a selection")
    @MainActor func independentSelections() throws {
        let settings = test.providers.assistant
        settings.brain = .cloud
        settings.cloud = .openAI
        settings.cloudModel = "writer"
        try test.providers.saveKey("writer-key", for: .api(.openAI))
        let draft = try #require(settings.selection)
        #expect(draft == ModelSelection(connection: .openAI, modelID: "writer"))

        settings.cloud = .anthropic
        settings.cloudModel = "critic"
        try test.providers.saveKey("critic-key", for: .api(.anthropic))
        let review = try #require(settings.selection)
        let first = try settings.providers.planner(for: draft)
        let second = try settings.providers.planner(for: review)
        #expect((first as? ResponsesPlanner)?.model == "writer")
        #expect((first as? ResponsesPlanner)?.key == "writer-key")
        #expect((second as? AnthropicPlanner)?.model == "critic")
        #expect(settings.selection == review)
    }
}

extension ProviderTests {
    @Test("Changing the destination bumps the revision even after switching back")
    @MainActor func pendingQuestion() {
        let settings = test.providers.assistant
        settings.cloud = .openAI
        settings.brain = .cloud
        let original = settings.selection
        let revision = settings.selectionRevision
        var changed: [Bool] = []
        settings.onSelectionChange = { changed.append($0) }
        settings.localVoice = .kokoro
        #expect(settings.selectionRevision == revision)
        settings.cloud = .anthropic
        settings.cloud = .openAI
        #expect(settings.selection == original)
        #expect(settings.selectionRevision != revision)
        #expect(changed == [false, false])
        settings.brain = .off
        #expect(changed == [false, false, true])
    }

    @Test("Only the selected account losing its model releases the shortcut")
    @MainActor func emptyCatalog() async throws {
        let login = try ChatGPTFixture()
        let providers = test.reopen(http: ProviderTestHTTP { try login.respond($0) })
        let settings = providers.assistant
        let profile = try await login.select(in: providers)
        var changed = false
        settings.onSelectionChange = { changed = $0 }
        try await providers.load(.chatGPT(UUID())) { [] }
        #expect(settings.isOn && !changed)
        try await providers.load(.chatGPT(profile.id)) { [] }
        #expect(changed && !settings.isOn && settings.selection == nil)
        #expect(settings.cloudModel.isEmpty && settings.chatGPTID == profile.id)
    }

    @Test("Saving a key after switching providers keeps it with the original provider")
    @MainActor func delayedSave() throws {
        let settings = test.providers.assistant
        settings.brain = .cloud
        settings.cloud = .anthropic
        try test.providers.saveKey("openai-only", for: .api(.openAI))
        #expect(!test.providers.hasKey(.api(.anthropic)))
        #expect(throws: AssistantError.self) { try settings.makePlanner() }
        settings.cloud = .openAI
        #expect((try settings.makePlanner() as? ResponsesPlanner)?.key == "openai-only")
    }
}
