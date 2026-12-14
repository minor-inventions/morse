import Foundation
import Synchronization
import Testing

@testable import MorseModels

final class ProviderTestKeys: KeyStore, Sendable {
    private let values = Mutex<[String: String]>([:])

    func key(for account: String) -> String? { values.withLock { $0[account] } }
    func setKey(_ key: String?, for account: String) throws { values.withLock { $0[account] = key } }
}

@Suite struct ProviderTests {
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
        let defaults = UserDefaults(suiteName: "provider-tests-\(UUID())")!
        let settings = AssistantSettings(defaults: defaults, keys: ProviderTestKeys())
        settings.brain = .cloud
        settings.cloud = .openAI
        settings.cloudModel = "writer"
        try settings.setKey("writer-key")
        let draft = try #require(settings.selection)
        #expect(draft == ModelSelection(connection: .openAI, modelID: "writer"))

        settings.cloud = .anthropic
        settings.cloudModel = "critic"
        try settings.setKey("critic-key")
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
        let settings = AssistantSettings(
            defaults: UserDefaults(suiteName: "provider-tests-\(UUID())")!, keys: ProviderTestKeys())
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

    @MainActor
    @Test("Accounts with the same label remember independent models. A disconnected plan never becomes API billing")
    func accountChoices() async throws {
        let defaults = UserDefaults(suiteName: "provider-tests-\(UUID())")!
        let keys = ProviderTestKeys()
        let first = AssistantSettings(defaults: defaults, keys: keys)
        first.brain = .cloud
        first.cloud = .openAI
        first.cloudModel = "paid"
        try first.setKey("paid-key")
        first.cloud = .chatGPT
        #expect(!first.isOn)
        #expect(first.selection == nil)
        #expect(!first.hasKey)
        let home = try await savedAccount(keys, client: "home")
        let work = try await savedAccount(keys, client: "work")
        first.chooseChatGPT(home)
        #expect(!first.isOn)
        first.cloudModel = "personal"
        first.chooseChatGPT(work)
        #expect(first.cloudModel.isEmpty)
        first.cloudModel = "work"
        let restored = AssistantSettings(defaults: defaults, keys: keys)
        #expect(restored.chatGPTIDs == [home.id, work.id])
        guard AssistantSettings.Cloud.available.contains(.chatGPT) else {
            #expect(restored.brain == .off && !restored.isOn && restored.selection == nil)
            return
        }
        #expect(restored.selection == ModelSelection(connection: .chatGPT(work.id), modelID: "work"))
        #expect(restored.isOn)
        #expect(!restored.allowsActionTools)
        restored.chooseChatGPT(home)
        #expect(restored.cloudModel == "personal")
        #expect(restored.selection?.connection == .chatGPT(home.id))
        restored.chooseChatGPT(nil)
        #expect(!restored.isOn)
        #expect(throws: AssistantError.self) { try restored.makeAssistant() }
        restored.cloud = .openAI
        #expect(restored.cloudModel == "paid")
        #expect(restored.hasKey)
        #expect(restored.chatGPTHostID == first.chatGPTHostID)
        #expect(!defaults.dictionaryRepresentation().values.contains { "\($0)".contains("paid-key") })
    }

    private func savedAccount(_ keys: ProviderTestKeys, client: String) async throws -> ChatGPTAccount {
        let fixture = try ChatGPTFixture(client: client)
        let accounts = ChatGPTAccounts(keys: keys, http: ProviderTestHTTP { try fixture.respond($0) })
        return try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
    }

    @Test("An empty plan catalog releases the assistant keys and wake word only for the selected account")
    @MainActor func emptyCatalog() async throws {
        guard AssistantSettings.Cloud.available.contains(.chatGPT) else { return }
        let keys = ProviderTestKeys()
        let settings = AssistantSettings(defaults: UserDefaults(suiteName: "providers-\(UUID())")!, keys: keys)
        settings.brain = .cloud
        settings.cloud = .chatGPT
        let profile = try await savedAccount(keys, client: "work")
        settings.chooseChatGPT(profile)
        settings.cloudModel = "active"
        var changed = false
        settings.onSelectionChange = { changed = $0 }
        #expect(!settings.reconcileModels([], for: .chatGPT(UUID())))
        #expect(settings.isOn && !changed)
        #expect(settings.reconcileModels([], for: .chatGPT(profile.id)))
        #expect(changed && !settings.isOn && settings.selection == nil)
        #expect(settings.cloudModel.isEmpty && settings.chatGPTID == profile.id)
    }

    @Test("A cached account menu entry cannot re-enable a signed-out account")
    @MainActor func staleProfile() async throws {
        guard AssistantSettings.Cloud.available.contains(.chatGPT) else { return }
        let keys = ProviderTestKeys()
        let settings = AssistantSettings(
            defaults: UserDefaults(suiteName: "providers-\(UUID())")!, keys: keys,
            http: ProviderTestHTTP { _ in (403, "") })
        settings.brain = .cloud
        settings.cloud = .chatGPT
        let profile = try await savedAccount(keys, client: "work")
        settings.chooseChatGPT(profile)
        settings.cloudModel = "model"
        #expect(settings.isOn)
        settings.chooseChatGPT(nil)
        _ = try await settings.providers.chatGPT.signOut(profile.id)
        settings.chooseChatGPT(profile)
        #expect(!settings.isOn && settings.chatGPTID == nil)
        #expect(settings.accountIssue == .signIn)
    }
}

extension ProviderTests {
    @Test("Saving a key after switching providers keeps it with the original provider")
    @MainActor func delayedSave() throws {
        let keys = ProviderTestKeys()
        let settings = AssistantSettings(defaults: UserDefaults(suiteName: "providers-\(UUID())")!, keys: keys)
        settings.brain = .cloud
        settings.cloud = .anthropic
        try settings.setKey("openai-only", for: .openAI)
        #expect(!settings.hasKey)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        settings.cloud = .openAI
        #expect((try settings.makeAssistant() as? OpenAICompatibleAssistant)?.key == "openai-only")
    }
}

extension ProviderTests {
    @Test("Installed Claude Code, the Anthropic key and Antigravity keep separate models and account state")
    @MainActor func claudeCode() throws {
        let defaults = UserDefaults(suiteName: "providers-\(UUID())")!
        let keys = ProviderTestKeys()
        let settings = AssistantSettings(defaults: defaults, keys: keys)
        settings.cloud = .anthropic
        settings.brain = .cloud
        try settings.setKey("paid-key")
        settings.cloudModel = "api-model"
        settings.localVoice = .phonon
        settings.seesPictures = true
        settings.cloud = try #require(AssistantSettings.Cloud.available.first { $0.rawValue == "claudeCode" })
        #expect(settings.connection == .claudeCode && settings.destination == "Claude Code")
        #expect(settings.spokenQuestionsOnly && !settings.allowsActionTools)
        #expect(!settings.hasKey && settings.warmupURL == nil)
        #expect(!settings.isOn && settings.selection == nil)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        let claude = [ProviderModel(id: "claude-test", name: "Sonnet")]
        #expect(!settings.reconcileModels(claude, for: .claudeCode))
        settings.cloudModel = "claude-test"
        #expect(settings.isOn && settings.agentModels == claude)
        #expect(try settings.makeAssistant() is AgentAssistant<ClaudeCode>)
        #expect(settings.voice == .mac && settings.localVoice == .phonon)
        #expect(defaults.string(forKey: "assistantBrain").flatMap(AssistantSettings.Brain.init(rawValue:)) == nil)

        let restored = AssistantSettings(defaults: defaults, keys: keys)
        #expect(restored.selection == settings.selection && restored.agentModels == nil)
        // The same model ID can have a different bill and different context permissions.
        restored.cloud = .anthropic
        #expect(restored.cloudModel == "api-model" && restored.hasKey)
        restored.cloudModel = "claude-test"
        let apiRevision = restored.selectionRevision
        restored.cloud = .claudeCode
        #expect(restored.selectionRevision > apiRevision && restored.selection == settings.selection)
        restored.answerFailed(.badModel, for: apiRevision)
        #expect(restored.cloudModel == "claude-test" && restored.spokenQuestionsOnly && !restored.hasKey)
        let previous = restored.selectionRevision
        restored.cloud = .antigravity
        restored.cloudModel = "gemini"
        #expect(!restored.reconcileModels(claude, for: .claudeCode))
        restored.answerFailed(.badModel, for: previous)
        #expect(restored.isOn && restored.cloudModel == "gemini" && restored.agentModels == nil)
        restored.cloud = .claudeCode
        #expect(restored.cloudModel == "claude-test")
        restored.disconnectAgent()
        #expect(!restored.isOn && restored.cloudModel.isEmpty)
        restored.cloud = .anthropic
        #expect(restored.hasKey && restored.cloudModel == "claude-test" && restored.seesPictures)
        #expect(!restored.spokenQuestionsOnly && restored.allowsActionTools)
        #expect(try restored.makeAssistant() is AnthropicAssistant)
        restored.cloud = .claudeCode
        #expect(!restored.isOn)
    }

    @Test("Ask requires a chosen Antigravity model, keeps the voice independent and never uses the paid API")
    @MainActor func antigravity() throws {
        let defaults = UserDefaults(suiteName: "providers-\(UUID())")!
        let keys = ProviderTestKeys()
        let settings = AssistantSettings(defaults: defaults, keys: keys)
        settings.brain = .cloud
        settings.cloud = .openAI
        try settings.setKey("paid-key")
        settings.cloudModel = "paid"
        settings.localVoice = .phonon
        settings.seesPictures = true
        let agent = try #require(AssistantSettings.Cloud.available.first { $0.rawValue == "antigravity" })
        settings.cloud = agent
        let connection = try #require(settings.connection)
        #expect(connection == .antigravity && connection.name == "Antigravity")
        #expect(settings.spokenQuestionsOnly)
        #expect(!settings.isOn && settings.selection == nil)
        #expect(!settings.hasKey && settings.warmupURL == nil && !settings.allowsActionTools)
        #expect(throws: AssistantError.self) { try settings.makeAssistant() }
        settings.cloudModel = "gemini-test"
        #expect(settings.isOn)
        #expect(try settings.makeAssistant() is AgentAssistant<Antigravity>)
        #expect(settings.voice == .mac && settings.localVoice == .phonon)
        #expect(defaults.string(forKey: "assistantBrain").flatMap(AssistantSettings.Brain.init(rawValue:)) == nil)
        let restored = AssistantSettings(defaults: defaults, keys: keys)
        #expect(restored.selection == ModelSelection(connection: connection, modelID: "gemini-test"))
        restored.cloud = .openAI
        #expect(!restored.spokenQuestionsOnly)
        #expect(!restored.reconcileModels([], for: connection))
        #expect(restored.seesPictures && restored.cloudModel == "paid" && restored.hasKey)
        restored.cloud = agent
        var deactivated = false
        restored.onSelectionChange = { deactivated = $0 }
        #expect(restored.reconcileModels([], for: connection))
        #expect(deactivated && !restored.isOn)
        let disconnected = AssistantSettings(defaults: defaults, keys: keys)
        #expect(disconnected.cloud == agent && !disconnected.isOn && disconnected.cloudModel.isEmpty)
    }
}

extension ProviderTests {
    @Test(
        "A missing CLI account or model releases Ask, a timeout keeps it, and an API provider is untouched",
        arguments: [AssistantSettings.Cloud.antigravity, .claudeCode])
    @MainActor func agentFailure(_ agent: AssistantSettings.Cloud) throws {
        let settings = AssistantSettings(
            defaults: UserDefaults(suiteName: "providers-\(UUID())")!, keys: ProviderTestKeys())
        settings.brain = .cloud
        settings.cloud = agent
        let connection = try #require(settings.connection)
        let list = [ProviderModel(id: "one", name: "First"), ProviderModel(id: "two", name: "Second")]
        #expect(!settings.reconcileModels(list, for: connection))
        settings.cloudModel = "one"
        let first = settings.selectionRevision
        settings.answerFailed(.timeout, for: first)
        #expect(settings.isOn && settings.agentModels == list)
        settings.answerFailed(.unreachable, for: first)
        #expect(settings.isOn && settings.agentModels == list)
        settings.answerFailed(.notSetUp("Sign in again."), for: first)
        #expect(!settings.isOn && settings.cloudModel.isEmpty && settings.agentModels == nil)
        #expect(!settings.reconcileModels(list, for: connection))
        settings.cloudModel = "two"
        settings.answerFailed(.badModel, for: settings.selectionRevision)
        #expect(!settings.isOn && settings.cloudModel.isEmpty && settings.agentModels == nil)
        #expect(!settings.reconcileModels(list, for: connection))
        settings.cloudModel = "one"
        // An interrupted spoken error can arrive after reconnecting to the same model.
        settings.answerFailed(.badModel, for: first)
        #expect(settings.isOn && settings.cloudModel == "one" && settings.agentModels == list)
        #expect(settings.reconcileModels([list[1]], for: connection))
        #expect(!settings.isOn && settings.agentModels == [list[1]])
        settings.cloud = .anthropic
        settings.cloudModel = "api"
        settings.answerFailed(.badModel, for: settings.selectionRevision)
        #expect(settings.isOn && settings.cloudModel == "api" && settings.agentModels == nil)
        #expect(!settings.reconcileModels(list, for: connection))
        #expect(settings.agentModels == nil)
    }
}
