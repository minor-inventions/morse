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
                        data: {"choices":[{"delta":{"content":"Draft."},"finish_reason":null}]}
                        data: {"choices":[{"delta":{},"finish_reason":"stop"}]}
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
        let draft = try providers.assistant(for: ModelSelection(connection: .openAI, modelID: "writer"))
        let review = try providers.assistant(for: ModelSelection(connection: .anthropic, modelID: "critic"))
        async let first = draft.answer(Question(text: "draft-only")).reduce("", +)
        async let second = review.answer(Question(text: "review-only")).reduce("", +)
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
        let first = try settings.providers.assistant(for: draft)
        let second = try settings.providers.assistant(for: review)
        #expect((first as? OpenAICompatibleAssistant)?.model == "writer")
        #expect((first as? OpenAICompatibleAssistant)?.key == "writer-key")
        #expect((second as? AnthropicAssistant)?.model == "critic")
        #expect(settings.selection == review)
        #expect(settings.voice == .mac)
    }
}

extension ProviderTests {
    @Test("Changing the destination invalidates a pending question even after switching back")
    @MainActor func pendingQuestion() {
        let settings = test.providers.assistant
        settings.brain = .local
        let original = settings.selection
        let revision = settings.selectionRevision
        var changed: [Bool] = []
        settings.onSelectionChange = { changed.append($0) }
        settings.localVoice = .phonon
        settings.cloud = .anthropic
        #expect(settings.selectionRevision == revision)
        settings.brain = .cloud
        settings.brain = .local
        #expect(settings.selection == original)
        #expect(settings.selectionRevision != revision)
        #expect(changed == [false, false])
        settings.brain = .off
        #expect(changed == [false, false, true])
    }

    @Test("Only the selected account losing its model releases the shortcut and wake word")
    @MainActor func emptyCatalog() async throws {
        guard AssistantSettings.Cloud.available.contains(.chatGPT) else { return }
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
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        settings.cloud = .openAI
        #expect((try settings.makeAssistant() as? OpenAICompatibleAssistant)?.key == "openai-only")
    }
}

extension ProviderTests {
    @Test("Installed Claude Code, the Anthropic key and Antigravity keep separate models and account state")
    @MainActor func claudeCode() async throws {
        let settings = test.providers.assistant
        settings.cloud = .anthropic
        settings.brain = .cloud
        try test.providers.saveKey("paid-key", for: .api(.anthropic))
        settings.cloudModel = "api-model"
        settings.localVoice = .phonon
        settings.seesPictures = true
        settings.cloud = try #require(AssistantSettings.Cloud.available.first { $0.rawValue == "claudeCode" })
        #expect(settings.connection == .claudeCode && settings.destination == "Claude Code")
        #expect(settings.spokenQuestionsOnly && !settings.allowsActionTools)
        #expect(settings.connection?.keyAccount == nil && settings.warmupURL == nil)
        #expect(!settings.isOn && settings.selection == nil)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        let claude = [ProviderModel(id: "claude-test", name: "Sonnet")]
        try await test.providers.load(.claudeCode) { claude }
        #expect(test.providers.select(ModelSelection(connection: .claudeCode, modelID: "claude-test")))
        #expect(settings.isOn && test.providers.catalogs[.claudeCode] == claude)
        #expect(try settings.makeAssistant() is AgentAssistant<ClaudeCode>)
        #expect(settings.voice == .mac && settings.localVoice == .phonon)
        #expect(test.defaults.string(forKey: "assistantBrain").flatMap(AssistantSettings.Brain.init(rawValue:)) == nil)

        let reopened = test.reopen()
        let restored = reopened.assistant
        #expect(restored.selection == settings.selection && reopened.catalogs[.claudeCode] == nil)
        // The same model ID can have a different bill and different context permissions.
        restored.cloud = .anthropic
        #expect(restored.cloudModel == "api-model" && restored.connection?.keyAccount == "anthropic")
        restored.cloudModel = "claude-test"
        let apiRevision = restored.selectionRevision
        restored.cloud = .claudeCode
        #expect(restored.selectionRevision > apiRevision && restored.selection == settings.selection)
        reopened.answerFailed(.badModel, for: apiRevision)
        #expect(
            restored.cloudModel == "claude-test" && restored.spokenQuestionsOnly
                && restored.connection?.keyAccount == nil)
        let previous = restored.selectionRevision
        restored.cloud = .antigravity
        restored.cloudModel = "gemini"
        try await reopened.load(.claudeCode) { claude }
        reopened.answerFailed(.badModel, for: previous)
        #expect(restored.isOn && restored.cloudModel == "gemini" && reopened.catalogs[.antigravity] == nil)
        restored.cloud = .claudeCode
        #expect(restored.cloudModel == "claude-test")
        reopened.disconnect(.claudeCode)
        #expect(!restored.isOn && restored.cloudModel.isEmpty && reopened.catalogs[.claudeCode] == nil)
        restored.cloud = .anthropic
        restored.brain = .cloud
        #expect(
            restored.connection?.keyAccount == "anthropic" && restored.cloudModel == "claude-test"
                && restored.seesPictures)
        #expect(!restored.spokenQuestionsOnly && restored.allowsActionTools)
        #expect(try restored.makeAssistant() is AnthropicAssistant)
        restored.cloud = .claudeCode
        #expect(!restored.isOn)
    }

    @Test("Ask requires a chosen Antigravity model, keeps the voice independent and never uses the paid API")
    @MainActor func antigravity() async throws {
        let settings = test.providers.assistant
        settings.brain = .cloud
        settings.cloud = .openAI
        try test.providers.saveKey("paid-key", for: .api(.openAI))
        settings.cloudModel = "paid"
        settings.localVoice = .phonon
        settings.seesPictures = true
        let agent = try #require(AssistantSettings.Cloud.available.first { $0.rawValue == "antigravity" })
        settings.cloud = agent
        let connection = try #require(settings.connection)
        #expect(connection == .antigravity && connection.name == "Antigravity")
        #expect(settings.spokenQuestionsOnly)
        #expect(!settings.isOn && settings.selection == nil)
        #expect(settings.connection?.keyAccount == nil && settings.warmupURL == nil && !settings.allowsActionTools)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        settings.cloudModel = "gemini-test"
        #expect(settings.isOn)
        #expect(try settings.makeAssistant() is AgentAssistant<Antigravity>)
        #expect(settings.voice == .mac && settings.localVoice == .phonon)
        #expect(test.defaults.string(forKey: "assistantBrain").flatMap(AssistantSettings.Brain.init(rawValue:)) == nil)
        let reopened = test.reopen()
        let restored = reopened.assistant
        #expect(restored.selection == ModelSelection(connection: connection, modelID: "gemini-test"))
        restored.cloud = .openAI
        #expect(!restored.spokenQuestionsOnly)
        try await reopened.load(connection) { [] }
        #expect(restored.seesPictures && restored.cloudModel == "paid")
        #expect((try restored.makeAssistant() as? OpenAICompatibleAssistant)?.key == "paid-key")
        restored.cloud = agent
        var deactivated = false
        restored.onSelectionChange = { deactivated = $0 }
        try await reopened.load(connection) { [] }
        #expect(deactivated && !restored.isOn)
        let disconnected = test.reopen().assistant
        #expect(disconnected.cloud == agent && !disconnected.isOn && disconnected.cloudModel.isEmpty)
    }
}

extension ProviderTests {
    @Test(
        "Only current failures invalidate an installed model. A refresh can restore it.",
        arguments: [ProviderConnection.antigravity, .claudeCode, .codex])
    @MainActor func agentFailure(_ source: ProviderConnection) async throws {
        let providers = test.providers
        let settings = providers.assistant
        let list = [ProviderModel(id: "one", name: "First"), ProviderModel(id: "two", name: "Second")]
        let one = ModelSelection(connection: source, modelID: "one")
        let two = ModelSelection(connection: source, modelID: "two")
        try await providers.load(source) { list }
        #expect(providers.select(one))
        let first = settings.selectionRevision
        for error in [AssistantError.timeout, .unreachable] {
            providers.answerFailed(error, for: first)
            #expect(settings.isOn && providers.catalogs[source] == list)
        }
        providers.answerFailed(.notSetUp("Sign in again."), for: first)
        #expect(!settings.isOn && settings.cloudModel.isEmpty && !providers.select(one))
        try await providers.load(source) { list }
        #expect(providers.select(two))
        providers.answerFailed(.badModel, for: settings.selectionRevision)
        #expect(!settings.isOn && settings.cloudModel.isEmpty && !providers.select(two))
        #expect(providers.catalogs[source] == [list[0]])
        try await providers.load(source) { list }
        #expect(providers.select(two))
        #expect(providers.select(one))
        // A late error from the original selection must not invalidate the new one.
        providers.answerFailed(.badModel, for: first)
        #expect(settings.isOn && settings.selection == one && providers.catalogs[source] == list)
        try await providers.load(source) { [list[1]] }
        #expect(!settings.isOn && providers.catalogs[source] == [list[1]])

        settings.cloud = .anthropic
        settings.cloudModel = "api"
        providers.answerFailed(.badModel, for: settings.selectionRevision)
        try await providers.load(source) { list }
        #expect(settings.isOn && settings.cloudModel == "api" && providers.catalogs[.anthropic] == nil)
    }
}
