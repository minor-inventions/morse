import Foundation
import Testing

@testable import MorseDictation
@testable import MorseModels

extension StreamedCleanupTests {
    @Test("Malformed data invalidates cleanup even when the provider later signals completion")
    func malformedData() async {
        let broken = """
            data: {"choices":[{"delta":{"content":"Please"}}]}
            data: {
            data: {"choices":[{"delta":{"content":" send."}}]}
            data: [DONE]
            """
        let openAI = OpenAICompatibleCleanup(
            provider: .openAI, baseURL: CleanupProvider.openAI.address!, model: "m", key: "k",
            http: ProviderTestHTTP { _ in (200, broken) })
        await #expect(throws: CleanupError.unusable) { try await openAI.clean("hello") }

        let damaged = Self.anthropicStream.replacingOccurrences(of: "event: message_delta", with: "data: {")
        let anthropic = AnthropicCleanup(model: .claudeHaiku, key: "k", http: ProviderTestHTTP { _ in (200, damaged) })
        await #expect(throws: CleanupError.unusable) { try await anthropic.clean("hello") }
    }
}
