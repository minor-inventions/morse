import Foundation
import Testing

@testable import MorseModels

@Suite(.serialized) struct ClaudeCLIPluginTests {
    private let scratch = TestFolder()

    private static let bundled = [
        "cc-plugin-agents-md", "cc-plugin-privacy", "cc-plugin-plugin-authoring",
        "cc-plugin-flag-gate", "cc-plugin-flag", "cc-plugin-verbs",
    ]

    private static func entry(_ name: String) -> [String: String] {
        ["name": name, "path": "builtin", "source": "\(name)@builtin"]
    }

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

    @Test("Accept the built-in rows reported by Claude Code 2.1.353 and subsets")
    func builtIns() async throws {
        for names in [Self.bundled, [Self.bundled[0]], []] {
            let cli = try fixture(["plugins": names.map(Self.entry)])
            _ = try await cli.client.models()
            let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
            var reply = ""
            for try await piece in planner.plan(ClaudeCLITests.turn) { reply += piece }
            #expect(reply == "OK")
            #expect(try cli.userFrames().count == 1)
        }
    }

    @Test("Reject unverified plugins and other capabilities before delivering any text")
    func refuse() async throws {
        let known = Self.entry("cc-plugin-privacy")
        let cases: [[String: Any]] = [
            [:], ["plugins": NSNull()], ["plugins": known], ["plugins": [false]],
            ["plugins": [known, known]], ["plugins": [known, Self.entry("cc-plugin-unknown")]],
            ["plugins": [Self.entry("cc-plugin-priv\u{0430}cy")]],
            ["plugins": [["name": "cc-plugin-privacy", "path": "builtin"]]],
            ["plugins": [known.merging(["path": "/tmp/builtin"]) { _, new in new }]],
            ["plugins": [known.merging(["source": "cc-plugin-privacy@external"]) { _, new in new }]],
            ["plugins": [known.merging(["source": "cc-plugin-flag@builtin"]) { _, new in new }]],
            ["plugins": [known.merging(["extra": "unknown"]) { _, new in new }]],
            ["plugins": [known], "plugin_errors": [["type": "hook-load-failed"]]],
            ["plugins": [known], "tools": ["Read"]], ["plugins": [known], "skills": ["skill"]],
            ["plugins": [known], "mcp_servers": [["name": "external"]]],
        ]
        for fields in cases {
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
