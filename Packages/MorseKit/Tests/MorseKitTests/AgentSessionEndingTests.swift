import Testing

@testable import MorseDo

@MainActor
@Suite struct AgentSessionEndingTests {
    @Test("A second refusal stays up for its own full linger, not what was left of the first's")
    func refusedTwice() async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        session.couldNotStart("Nothing heard")
        try await clock.waitForTimers()
        clock.advance(by: .seconds(2))
        session.couldNotStart("Add a key first")
        try await clock.waitForTimers()
        clock.advance(by: AgentSession.linger - .seconds(2))
        // timing-ok: an absence check; the first refusal's timer, had it fired, has run by then.
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.phase == .failed("Add a key first"))
        clock.advance(by: .seconds(2))
        for _ in 0..<500 where session.phase != .idle {
            try await Task.sleep(for: .milliseconds(5))  // timing-ok: a capped poll for the timer's own task
        }
        #expect(session.phase == .idle)
    }
}
