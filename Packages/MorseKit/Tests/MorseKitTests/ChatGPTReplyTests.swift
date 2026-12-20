import Foundation
import Testing

@testable import MorseChatGPT

@Suite struct ChatGPTReplyTests {
    @Test func completeReplyKeepsPartsSeparate() async throws {
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access")
            #expect(request.timeoutInterval == 45)
            let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
            #expect(body["model"] == "example")
            return (
                200,
                """
                data: {"type":"response.output_text.delta","output_index":0,"delta":"One"}
                data: {"type":"response.output_text.delta","output_index":0,"delta":"."}
                data: {"type":"response.output_text.delta","output_index":1,"delta":"Two."}
                data: {"type":"response.completed"}
                """
            )
        }
        let accounts = ChatGPTAccounts(keys: ProviderTestKeys(), http: http)
        let profile = try await accounts.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let output = try await accounts.reply(for: profile.id, timeout: 45) { ["model": "example"] }
        #expect(output == "One.\nTwo.")
    }
}
