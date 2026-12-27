import Foundation
import Testing

@testable import MorseModels

struct ClaudeReplyTests {
    private func decode(_ frames: [String], receive: (String) -> Void) throws {
        var input = frames.makeIterator()
        var reply = ClaudeReply()
        try reply.stream(
            model: "claude-test",
            next: {
                let frame = input.next()
                return Data(try #require(frame).utf8)
            }, receive: receive)
    }

    @Test(
        "Missing, null and built-in plugin lists permit plain text",
        arguments: [
            "", #","plugins":null"#, #","plugins":[{"name":"synthetic","path":"builtin"}]"#,
        ])
    func pluginMetadata(_ field: String) throws {
        let frame = ClaudeCLITests.initialFrame.replacingOccurrences(of: #","plugins":[]"#, with: field)
        var text = ""
        try decode([
            frame,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"OK"}}}"#,
            #"{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}"#,
        ]) { text += $0 }
        #expect(text == "OK")
    }

    @Test("A new text block cannot extend a control number, and text before init is never delivered")
    func textBlocks() throws {
        let delta =
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"press #1"}}}"#
        #expect(throws: AssistantError.cutOff) {
            try decode([delta]) { _ in Issue.record("Text before initialization") }
        }
        var text = ""
        try decode([
            ClaudeCLITests.initialFrame,
            #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"text"}}}"#,
            delta,
            #"{"type":"stream_event","event":{"type":"content_block_start","index":1,"content_block":{"type":"text"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"2"}}}"#,
            #"{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}"#,
        ]) { text += $0 }
        #expect(text == "press #1\n2")
    }

    @Test(
        "Null capability lists do not establish an empty set of tools", arguments: ["tools", "skills", "mcp_servers"])
    func nullCapabilities(field: String) {
        let frame = ClaudeCLITests.initialFrame.replacingOccurrences(of: "\"\(field)\":[]", with: "\"\(field)\":null")
        #expect(throws: AssistantError.refused) {
            try decode([frame]) { _ in Issue.record("Unexpected text") }
        }
    }

    @Test(
        "Fail closed on a changed model, tools, permission requests or an incomplete result",
        arguments: [
            (#"{"type":"system","subtype":"model_refusal_fallback"}"#, AssistantError.refused),
            (#"{"type":"system","subtype":"model_fallback"}"#, .badModel),
            (
                #"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[{}],"skills":[],"plugin_errors":[{}]}"#,
                .refused
            ),
            (
                #"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":["x"]}"#,
                .refused
            ),
            (#"{"type":"assistant","message":{"content":[{"type":"tool_use"}]}}"#, .refused),
            (#"{"type":"assistant","parent_tool_use_id":"child"}"#, .refused),
            (#"{"type":"assistant","message":{"model":"other","content":[]}}"#, .badModel),
            (
                #"{"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"max_tokens"}}}"#,
                .cutOff
            ),
            (#"{"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"refusal"}}}"#, .refused),
            ("not-json", .cutOff),
            (
                #"{"type":"system","subtype":"init","model":"claude-test","tools":[],"skills":[],"mcp_servers":[],"plugin_errors":"invalid"}"#,
                .refused
            ),
            (#"{"type":"stream_event","session_id":"another","event":{}}"#, .refused),
            (#"{"type":"system","subtype":"init","model":"claude-test","tools":["Read"],"mcp_servers":[]}"#, .refused),
            (#"{"type":"system","subtype":"init","model":"claude-test","tools":[],"mcp_servers":[{}]}"#, .refused),
            (#"{"type":"result","stop_reason":"refusal"}"#, .refused),
            (#"{"type":"stream_event","event":{"content_block":{"type":"server_tool_use"}}}"#, .refused),
            (#"{"type":"stream_event","event":{"content_block":{"type":"mcp_tool_use"}}}"#, .refused),
            (#"{"type":"system","subtype":"init","model":"other","tools":[],"mcp_servers":[]}"#, .badModel),
            (#"{"type":"stream_event","event":{"type":"message_start","message":{"model":"other"}}}"#, .badModel),
            (#"{"type":"control_request","request":{"subtype":"can_use_tool"}}"#, .refused),
            (
                #"{"type":"stream_event","event":{"type":"content_block_start","content_block":{"type":"tool_use"}}}"#,
                .refused
            ),
            (
                #"{"type":"assistant","error":"authentication_failed"}"#,
                CLIError.signIn
            ),
            (#"{"type":"assistant","error":"model_not_found"}"#, .badModel),
            (#"{"type":"assistant","error":"billing_error"}"#, .busy),
            (#"{"type":"result","subtype":"success","is_error":true,"result":"private diagnostic"}"#, .cutOff),
            (
                #"{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn","result":"private"}"#,
                .cutOff
            ),
        ])
    func failure(response: String, expected: AssistantError) {
        #expect(throws: expected) {
            try decode([ClaudeCLITests.initialFrame, response]) { _ in Issue.record("Unexpected planner text") }
        }
    }
}
