import Foundation
import Testing

@testable import MorseModels
@testable import MorseShell
@testable import MorseSpeech

/// One key serves cleanup and summaries, so trouble with one mustn't cost the other.
extension SummaryRequestTests {
    /// Cleanup with the same key as the summary.
    func cleansUp(_ settings: ProviderSettings) async throws -> String? {
        let provider = try #require(settings.cleanup.provider)
        #expect(settings.canUse(provider) && settings.problem(for: .cleanup) == nil)
        if provider == .anthropic {
            return try await settings.cleanup.anthropic(#require(provider.models.first))?.complete(
                instructions: "R", prompt: "um", firstText: {})
        }
        return try await settings.cleanup.chatCompletions(model: settings.cleanup.model)?.complete(
            instructions: "R", prompt: "um", firstText: {})
    }

    /// `refuses` picks the requests the server answers with `status`.
    func shared(
        _ provider: CleanupProvider, _ status: Int, refuses: @escaping @Sendable (URLRequest) -> Bool
    ) throws -> ProviderSettings {
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                refuses($0) ? (status, "{}") : (200, provider == .anthropic ? Self.claude : Self.chat)
            })
        try settings.saveKey("key", for: .api(provider))
        let model = try #require(provider.models.first?.id)
        try #require(settings.selectCleanup(provider, model: model, address: settings.cleanup.address(for: provider)))
        return settings
    }

    @Test("A key that can write but not list keeps working", arguments: [CleanupProvider.openAI, .anthropic])
    func cantList(_ provider: CleanupProvider) async throws {
        let settings = try shared(provider, 403) { $0.httpMethod != "POST" }
        await #expect(throws: AssistantError.server(403)) { try await settings.load(.api(provider)) }
        #expect(settings.problem(.api(provider)) == nil)
        #expect(settings.recommended(from: .api(provider)).map(\.task) == [.cleanup])
        #expect(try await cleansUp(settings) == "Title: Hi")
    }

    @Test("A summary the account isn't allowed says so, and cleanup keeps working")
    func cantSummarize() async throws {
        for (provider, id) in [(CleanupProvider.openAI, "gpt-6.1-terra"), (.anthropic, "claude-sonnet-5-6")] {
            let settings = try shared(provider, 403) {
                String(decoding: $0.httpBody ?? Data(), as: UTF8.self).contains("Priya")
            }
            let model = SummaryModel.api(provider, id, address: settings.cleanup.address(for: provider))
            await #expect(throws: CleanupError.server(403)) { try await write(settings, model) }
            #expect(settings.problem(.api(provider)) == nil)
            #expect(try await cleansUp(settings) == "Title: Hi")
        }
    }

    @Test("A 401 from the list still rejects the key, and cleanup still takes its own 403 as a bad key")
    func stillRejected() async throws {
        let settings = try shared(.openAI, 401) { $0.httpMethod != "POST" }
        await #expect(throws: AssistantError.badKey) { try await settings.load(.openAI) }
        #expect(!settings.canUse(.openAI))
        let other = try shared(.openAI, 403) { _ in true }
        await #expect(throws: CleanupError.badKey) { try await cleansUp(other) }
    }

    @Test("A key the Keychain has but won't give sends nothing and isn't rejected")
    func unreadableKey() async throws {
        let sent = Sent()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                sent.add($0)
                return (200, $0.url?.host == "api.anthropic.com" ? Self.claude : Self.chat)
            })
        settings.cleanup.setAddress("https://example.org/v1", for: .other)
        let picks: [(CleanupProvider, String)] = [
            (.openAI, "gpt-6.1-terra"), (.anthropic, "claude-sonnet-5-6"), (.other, "some"),
        ]
        let models = picks.map { SummaryModel.api($0, $1, address: settings.cleanup.address(for: $0)) }
        for model in models { try settings.saveKey("key", for: model.item) }
        fixture.keys.trouble.withLock { $0 = .wontGive }
        for model in models {
            await #expect(throws: CleanupError.noKey) { try await write(settings, model) }
            #expect(settings.problem(model.item) == nil)
        }
        #expect(sent.all.isEmpty)
        let here = settings.cleanup.address(for: .ollama)
        #expect(try await write(settings, .api(.ollama, "qwen", address: here)) == "Title: Hi")
        #expect(sent.all.last?.value(forHTTPHeaderField: "Authorization") == nil)
    }
}
