import Foundation
import Testing

@testable import MorseModels

struct ClaudeReplyTests {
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
        var frames = [ClaudeCLITests.initialFrame, response].makeIterator()
        var reply = ClaudeReply()
        #expect(throws: expected) {
            try reply.stream(
                model: "claude-test",
                next: {
                    let frame = frames.next()
                    return Data(try #require(frame).utf8)
                },
                receive: { _ in Issue.record("Unexpected planner text") })
        }
    }
}
