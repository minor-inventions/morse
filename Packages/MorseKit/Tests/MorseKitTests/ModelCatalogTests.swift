import Foundation
import Testing

@testable import MorseModels

/// An in-memory provider. All tests use synthetic credentials.
struct ProviderTestHTTP: HTTP {
    let respond: @Sendable (URLRequest) throws -> (Int, String)

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, text) = try respond(request)
        return (
            Data(text.utf8),
            HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        )
    }
}

@Suite struct ModelCatalogTests {
    @Test("Local model choices refuse remote hosts, embedded credentials and query strings before contacting a server")
    func localOnly() async throws {
        let providers = ModelProviders(
            keys: ProviderTestKeys(),
            http: ProviderTestHTTP { _ in
                Issue.record("A rejected connection opened a request")
                throw URLError(.badURL)
            })
        for address in [
            "https://example.com/v1", "http://192.168.1.2:8080", "http://localhost@remote.example/v1",
            "http://user:pass@127.0.0.1", "http://localhost/v1?token=key", "file://localhost/tmp",
        ] {
            let connection = ProviderConnection.local(try #require(URL(string: address)))
            let selection = ModelSelection(connection: connection, modelID: "writer")
            #expect(throws: AssistantError.self) { try providers.assistant(for: selection) }
            await #expect(throws: AssistantError.self) { try await providers.models(for: connection) }
        }
    }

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
            case "http://127.0.0.1:8080/v1/models":
                #expect(apiKey == nil && bearer == nil)
                return (200, #"{"data":[{"id":"local-vl"}]}"#)
            default: throw URLError(.badURL)
            }
        }
        let providers = ModelProviders(keys: keys, http: http)
        #expect(try await providers.models(for: .openAI).map(\.id) == ["gpt-6-luna"])
        #expect(try await providers.models(for: .anthropic).map(\.name) == ["Claude X"])
        let local = ProviderConnection.local(URL(string: "http://127.0.0.1:8080/v1/")!)
        #expect(try await providers.models(for: local).map(\.id) == ["local-vl"])
    }

    @Test("Catalog errors distinguish an interrupted request from a provider failure")
    func interrupted() async throws {
        let server = ProviderConnection.local(URL(string: "http://127.0.0.1:8080/v1")!)
        let cancelled = ModelProviders(http: ProviderTestHTTP { _ in throw URLError(.cancelled) })
        await #expect(throws: CancellationError.self) { try await cancelled.models(for: server) }
        let failures: [(Int, AssistantError)] = [(401, .badKey), (500, .server(500)), (200, .cutOff)]
        for (status, error) in failures {
            let providers = ModelProviders(http: ProviderTestHTTP { _ in (status, "malformed response") })
            await #expect(throws: error) { try await providers.models(for: server) }
        }
    }

    @MainActor
    @Test("A rejected local address cannot put a pasted credential in preferences")
    func localPreferences() {
        let defaults = UserDefaults(suiteName: "local-settings-\(UUID())")!
        let settings = AssistantSettings(defaults: defaults, keys: ProviderTestKeys())
        settings.brain = .local
        for address in ["http://user:private-key@127.0.0.1", "http://localhost/v1?token=private-key"] {
            settings.localAddress = address
            #expect(settings.connection == nil)
            #expect(!defaults.dictionaryRepresentation().values.contains { "\($0)".contains("private-key") })
            let restored = AssistantSettings(defaults: defaults, keys: ProviderTestKeys())
            #expect(restored.connection == nil)
        }
        settings.localAddress = "http://127.0.0.1:11434/v1"
        let restored = AssistantSettings(defaults: defaults, keys: ProviderTestKeys())
        #expect(restored.localAddress == "http://127.0.0.1:11434/v1")
    }
}
