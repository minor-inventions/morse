import Foundation
import Testing

@testable import MorseModels

@Suite(.serialized) struct ClaudeCLIPluginTests {
    private let scratch = TestFolder()

    private static let inventory = (0..<10).map { ["name": "synthetic-\($0)", "path": "builtin"] }

    private func fixture(_ fields: [String: Any]) throws -> ClaudeFixture {
        var startup: [String: Any] = [
            "type": "system", "subtype": "init", "model": "claude-test",
            "tools": [], "skills": [], "mcp_servers": [],
        ]
        startup.merge(fields) { _, new in new }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: startup), as: UTF8.self)
        return try ClaudeFixture(
            scratch,
            answer: """
                echo '\(json)'
                echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"OK"}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """)
    }

    @Test("Plugin inventory alone never blocks a text stream or grants tools")
    func inventory() async throws {
        let cases: [[String: Any]] = [
            ["plugins": Self.inventory], [:], ["plugins": NSNull()], ["plugins": []],
            ["plugins": [["name": "synthetic", "path": "/synthetic/example"]]],
        ]
        for fields in cases {
            let cli = try fixture(fields)
            _ = try await cli.client.models()
            let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
            var reply = ""
            for try await piece in planner.plan(ClaudeCLITests.turn) { reply += piece }
            #expect(reply == "OK")
            #expect(try cli.userFrames().count == 1)
        }
    }

    @Test("Even with ten plugins, refuse active capabilities and plugin errors before delivering text")
    func refuse() async throws {
        let cases: [[String: Any]] = [
            ["plugin_errors": [["type": "hook-load-failed"]]], ["plugin_errors": "invalid"],
            ["tools": ["Read"]], ["skills": ["skill"]], ["mcp_servers": [["name": "external"]]],
            ["tools": NSNull()], ["skills": NSNull()], ["mcp_servers": NSNull()],
        ]
        for var fields in cases {
            fields["plugins"] = Self.inventory
            let cli = try fixture(fields)
            _ = try await cli.client.models()
            let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
            await #expect(throws: AssistantError.refused) {
                for try await _ in planner.plan(ClaudeCLITests.turn) { Issue.record("Unexpected output") }
            }
            // system.init arrives only after sending the first synthetic user frame.
            #expect(try cli.userFrames().count == 1)
        }
    }
}
