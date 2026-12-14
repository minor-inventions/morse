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
