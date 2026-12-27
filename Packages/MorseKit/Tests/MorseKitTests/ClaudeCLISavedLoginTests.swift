import Foundation
import Testing

@testable import MorseModels

@Suite(.serialized) struct ClaudeCLISavedLoginTests {
    private let scratch = TestFolder()
    private static let savedStatus =
        #"{"loggedIn":true,"authMethod":"claude.ai","apiProvider":"firstParty","email":"test@example.invalid"}"#

    @Test(
        "A saved login can omit both source fields when status and initialization identify the same account",
        arguments: ["", "fixture-login"])
    func savedLogin(localUser: String) async throws {
        let cli = try ClaudeFixture(
            scratch, account: #"{"apiProvider":"firstParty","email":"test@example.invalid"}"#,
            answer: """
                echo '{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":[]}'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"OK"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """,
            environment: ["USER": localUser, "UNRELATED_SECRET": "private"],
            check: #"test "${USER:-}" = "\#(localUser)""#, status: Self.savedStatus)
        _ = try await cli.client.models()
        #expect(cli.client.signInMethod == "Claude.ai")
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        var reply = ""
        for try await piece in planner.plan(ClaudeCLITests.turn) { reply += piece }
        #expect(reply == "OK")
        #expect(try cli.userFrames().count == 1)
        #expect(try cli.lines("statusChecks").count == 2)
        #expect(try !cli.lines("arguments").joined().contains("fixture-login"))
        #expect(try !cli.lines("input").joined().contains("fixture-login"))
    }

    @Test(
        "A matching email cannot override a conflicting source or a custom endpoint",
        arguments: [
            (#","tokenSource":null"#, [:]), (#","tokenSource":"none""#, [:]),
            (#","tokenSource":"unknown""#, [:]), (#","tokenSource":"CLAUDE_CODE_OAUTH_TOKEN""#, [:]),
            (#","apiKeySource":"helper""#, [:]),
            (#","apiKeySource":"ANTHROPIC_API_KEY""#, [:]), (#","apiKeySource":null"#, [:]),
            ("", ["ANTHROPIC_API_KEY": "synthetic"]), ("", ["ANTHROPIC_AUTH_TOKEN": "synthetic"]),
            ("", ["CLAUDE_CODE_OAUTH_TOKEN": "synthetic"]), ("", ["ANTHROPIC_BASE_URL": "https://test.invalid"]),
        ])
    func ambiguousLogin(fields: String, environment: [String: String]) throws {
        let json = #"{"apiProvider":"firstParty","email":"test@example.invalid"\#(fields)}"#
        let account = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let signIn = try JSONDecoder().decode(ClaudeSignIn.self, from: Data(Self.savedStatus.utf8))
        #expect(throws: CLIError.configuration) {
            try ClaudeRoute(account, signIn: signIn, environment: environment)
        }
    }

    @Test("An explicit token source cannot override a conflicting email")
    func conflictingEmail() throws {
        let signIn = try JSONDecoder().decode(ClaudeSignIn.self, from: Data(Self.savedStatus.utf8))
        let account = ["apiProvider": "firstParty", "email": "other@example.invalid", "tokenSource": "claude.ai"]
        #expect(throws: CLIError.changed) {
            try ClaudeRoute(account, signIn: signIn, environment: [:])
        }
    }

    @Test(
        "Missing or changed identity after discovery stops text and images before model selection",
        arguments: [
            #"{"apiProvider":"firstParty"}"#,
            #"{"apiProvider":"firstParty","email":"test@example.invalid","tokenSource":"claude.ai"}"#,
        ])
    func savedLoginDrift(account: String) async throws {
        let cli = try ClaudeFixture(
            scratch, account: #"'"$account"'"#,
            check: """
                account='{"apiProvider":"firstParty","email":"test@example.invalid"}'
                if [ -f "$dir/changed" ]; then account='\(account)'; fi
                """, status: Self.savedStatus)
        _ = try await cli.client.models()
        try Data().write(to: cli.root.appending(path: "changed"))
        await #expect(throws: AssistantError.self) {
            try await cli.client.plan(ClaudeCLITests.turn, model: "claude-test") { _ in Issue.record("Unexpected reply")
            }
        }
        #expect(try cli.userFrames().isEmpty)
        #expect(try !cli.requests().contains { $0["subtype"] == "set_model" })
    }
}
