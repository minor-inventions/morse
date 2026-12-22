import Foundation
import Testing

@testable import MorseModels

@Suite struct ModelCatalogTests {
    @Test("Model pickers contact only the requested server with its own credentials and no question")
    func discover() async throws {
        let keys = ProviderTestKeys()
        try keys.setKey("openai", for: "openai-compatible:api.openai.com")
        try keys.setKey("anthropic", for: "anthropic")
        let http = ProviderTestHTTP { request in
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            let bearer = request.value(forHTTPHeaderField: "Authorization")
            let apiKey = request.value(forHTTPHeaderField: "x-api-key")
            switch request.url?.absoluteString {
            case "https://api.openai.com/v1/models":
                #expect(bearer == "Bearer openai" && apiKey == nil)
                return (
                    200,
                    #"{"data":[{"id":"gpt-6-luna"},{"id":"gpt-6-luna"},{"id":" "},{"id":"text-embedding-3-small"}]}"#
                )
            case "https://api.anthropic.com/v1/models?limit=1000":
                #expect(apiKey == "anthropic" && bearer == nil)
                #expect(request.value(forHTTPHeaderField: "anthropic-version") != nil)
                return (200, #"{"data":[{"id":"claude-x","display_name":"Claude X"}]}"#)
            default: throw URLError(.badURL)
            }
        }
        let providers = ModelProviders(keys: keys, http: http)
        #expect(try await providers.models(for: .openAI).map(\.id) == ["gpt-6-luna"])
        #expect(try await providers.models(for: .anthropic).map(\.name) == ["Claude X"])
    }

    @Test("Speech endpoints stay out of OpenAI model pickers")
    func speechModels() async throws {
        let keys = ProviderTestKeys()
        try keys.setKey("test", for: "openai-compatible:api.openai.com")
        let providers = ModelProviders(
            keys: keys,
            http: ProviderTestHTTP { _ in
                (
                    200,
                    """
                    {"data":[{"id":"gpt-live-1.2"},{"id":"gpt-realtime"},{"id":"gpt-6-luna"},
                    {"id":"gpt-audio"},{"id":"tts-1"},{"id":"whisper-1"},{"id":"gpt-4o-transcribe"}]}
                    """
                )
            })
        #expect(try await providers.models(for: .openAI).map(\.id) == ["gpt-6-luna"])
    }

    @Test("Catalog errors distinguish an interrupted request from a provider failure")
    func interrupted() async throws {
        let keys = ProviderTestKeys()
        try keys.setKey("openai", for: "openai-compatible:api.openai.com")
        let cancelled = ModelProviders(keys: keys, http: ProviderTestHTTP { _ in throw URLError(.cancelled) })
        await #expect(throws: CancellationError.self) { try await cancelled.models(for: .openAI) }
        let failures: [(Int, AssistantError)] = [(401, .badKey), (500, .server(500)), (200, .cutOff)]
        for (status, error) in failures {
            let providers = ModelProviders(keys: keys, http: ProviderTestHTTP { _ in (status, "malformed response") })
            await #expect(throws: error) { try await providers.models(for: .openAI) }
        }
    }
}
