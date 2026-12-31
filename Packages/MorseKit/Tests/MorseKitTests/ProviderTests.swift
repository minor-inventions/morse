import Foundation
import Testing

@testable import MorseModels

@Suite struct ProviderTests {
    @Test("Concurrent jobs send only their own model, key and question to the chosen provider")
    func concurrentJobs() async throws {
        let http = ProviderTestHTTP { request in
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
                    data: {"choices":[{"delta":{"content":"Draft."},"finish_reason":"stop"}]}
                    data: [DONE]
                    """
                )
            case "api.anthropic.com":
                #expect(bearer == nil && apiKey == "review-key")
                #expect(body["model"] as? String == CleanupModel.claudeHaiku.id)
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
        }
        let writer = OpenAICompatibleCleanup(
            provider: .openAI, baseURL: OpenAICompatibleCleanup.openAI, model: "writer", key: "draft-key", http: http)
        let critic = AnthropicCleanup(model: .claudeHaiku, key: "review-key", http: http)
        async let first = writer.complete(instructions: "", prompt: "draft-only", firstText: {})
        async let second = critic.complete(instructions: "", prompt: "review-only", firstText: {})
        let replies = try await [first, second]
        #expect(replies == ["Draft.", "Review."])
    }
}
