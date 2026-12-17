import Foundation
import Synchronization
import Testing

@testable import MorseModels

/// Records each request and answers 200 with nothing.
private final class Recording: HTTP {
    let requests = Mutex<[URLRequest]>([])
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@Suite struct WarmupTests {
    @Test("Warming up sends one HEAD to the provider's root: no path, no key, no body")
    func headOnly() async throws {
        let http = Recording()
        let took = await Warmup.connect(to: URL(string: "https://api.openai.com/v1")!, http: http)
        #expect(took != nil)
        let request = try #require(http.requests.withLock { $0.first })
        #expect(request.httpMethod == "HEAD")
        #expect(request.url?.absoluteString == "https://api.openai.com/")
        #expect(request.httpBody == nil)
        #expect(request.allHTTPHeaderFields?.isEmpty ?? true)
    }

    @Test("Only https addresses are warmed: never a plain-text one")
    func httpsOnly() async {
        let http = Recording()
        #expect(await Warmup.connect(to: URL(string: "http://localhost:1234/v1")!, http: http) == nil)
        #expect(http.requests.withLock { $0.isEmpty })
    }

    @Test("Each planner warms its provider's address the same way, a key's or a plan's, carrying no key")
    func planners() async throws {
        let http = Recording()
        _ = await Planners.openAI(model: "m", key: "sk-secret", http: http).warm()
        _ = await Planners.anthropic(model: "m", key: "sk-secret", http: http).warm()
        _ = await ModelProviders(keys: ProviderTestKeys(), http: http).planner(chatGPT: UUID(), model: "m").warm()
        let requests = http.requests.withLock { $0 }
        #expect(
            requests.map { $0.url?.absoluteString } == [
                "https://api.openai.com/", "https://api.anthropic.com/", "https://api.openai.com/",
            ])
        #expect(requests.allSatisfy { $0.httpMethod == "HEAD" && ($0.allHTTPHeaderFields?.isEmpty ?? true) })
    }
}
