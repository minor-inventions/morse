import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels

/// Dictation's cleanup and the assistant are separate features: each picks its own model,
/// over the connections and keys they share.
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
        let planner = try #require(try settings.assistant.makePlanner() as? ResponsesPlanner)
        #expect(cleanup.model == "cleans" && planner.model == "answers")
        #expect(cleanup.key == "shared" && planner.key == "shared")

        #expect(settings.select(ModelSelection(connection: .openAI, modelID: "other")))
        #expect(settings.cleanup.model == "cleans")
    }
}
