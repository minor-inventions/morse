import Foundation
import Testing

@testable import MorseModels

/// Dictation's cleanup and the assistant are separate features: each picks its own model,
/// over the connections, keys and downloaded model they share.
@MainActor
@Suite struct FeatureModelTests {
    private let test = ProviderFixture()

    @Test("Cleanup and the assistant pick their own models over one connection and one key")
    func ownModelsOneConnection() throws {
        let settings = test.providers
        try settings.saveKey("shared", for: .api(.openAI))
        let answers = ModelSelection(connection: .openAI, modelID: "answers")
        #expect(settings.select(answers))
        var assistantChanges = 0
        settings.assistant.onSelectionChange = { _ in assistantChanges += 1 }
        let address = settings.cleanup.address(for: .openAI)
        #expect(settings.selectCleanup(.openAI, model: "cleans", address: address))
        #expect(assistantChanges == 0 && settings.assistant.selection == answers)

        let cleanup = try #require(settings.cleanup.forDictation as? OpenAICompatibleCleanup)
        let assistant = try #require(try settings.assistant.makeAssistant() as? OpenAICompatibleAssistant)
        #expect(cleanup.model == "cleans" && assistant.model == "answers")
        #expect(cleanup.key == "shared" && assistant.key == "shared")

        #expect(settings.select(ModelSelection(connection: .openAI, modelID: "other")))
        #expect(settings.cleanup.model == "cleans")
    }

    @Test("Cleanup and the assistant share the one downloaded model's engine")
    func oneLocalEngine() throws {
        let engine = SharedEngine()
        let settings = ProviderSettings(defaults: test.defaults, keys: test.keys, localText: engine)
        #expect(settings.selectLocalCleanup(.downloaded))
        #expect(settings.select(ModelSelection(connection: .onDevice, modelID: LocalTextModel.downloaded.rawValue)))

        let cleanup = try #require(settings.cleanup.forDictation as? LocalCleanup)
        let assistant = try #require(try settings.assistant.makeAssistant() as? AgentAssistant<LocalAgent>)
        #expect(cleanup.engine as AnyObject === engine)
        #expect(assistant.client.engine as AnyObject === engine)
    }
}

private final class SharedEngine: LocalTextEngine {
    var isInstalled: Bool { true }
    func prewarm() async {}
    func generate(
        instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) -> Void
    ) async throws {}
}
