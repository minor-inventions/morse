import Testing

@testable import MorseModels

@MainActor
@Suite struct CleanupCredentialBindingTests {
    @Test("A saved key only builds a connection for its selected provider and server")
    func selection() throws {
        let fixture = ProviderFixture()
        let settings = fixture.providers.cleanup
        settings.provider = .openAI
        try fixture.providers.saveKey("test-key", for: .api(.openAI))
        #expect(settings.anthropic(.claudeHaiku) == nil)
        let connection = try #require(settings.chatCompletions(model: "test-model"))
        #expect(connection.baseURL == CleanupProvider.openAI.address)
        #expect(connection.key == "test-key")

        settings.provider = .other
        settings.address = "https://other.example/v1"
        #expect(settings.chatCompletions(model: "test-model") == nil)
        settings.provider = .anthropic
        try fixture.providers.saveKey("another-key", for: .api(.anthropic))
        #expect(settings.chatCompletions(model: "test-model") == nil)
        #expect(settings.anthropic(.claudeHaiku) != nil)
    }
}
