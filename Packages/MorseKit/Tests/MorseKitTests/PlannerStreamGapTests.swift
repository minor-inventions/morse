import Testing

@testable import MorseModels

@Suite struct PlannerStreamGapTests {
    private func plan(between payload: String) -> AsyncThrowingStream<String, any Error> {
        let reply = """
            data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"click 5"}}
            data: \(payload)
            data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"12 38\\n"}}
            data: {"type":"message_stop"}
            """
        let http = ProviderTestHTTP { _ in (200, reply) }
        let planner = Planners.anthropic(model: "claude-haiku-5-5", key: "k", http: http)
        return planner.plan(PlannerTurn(instructions: "Write commands.", text: "Click", frame: nil))
    }

    @Test("A broken event cuts off the command before the next fragment reaches the parser")
    func malformed() async throws {
        var pieces = plan(between: "{").makeAsyncIterator()
        let first = try await pieces.next()
        #expect(first == "click 5")
        do {
            _ = try await pieces.next()
            Issue.record("Expected the stream to stop at the broken event")
        } catch AssistantError.cutOff {}
    }

    @Test("Unknown events can appear between command fragments")
    func unknown() async throws {
        var text = ""
        for try await piece in plan(between: #"{"type":"future_event"}"#) { text += piece }
        #expect(text == "click 512 38\n")
    }
}
