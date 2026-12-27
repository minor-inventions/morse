import Foundation
import Synchronization
import Testing

@testable import MorseDo
@testable import MorseModels

/// A reply with nothing to run is asked again once, as the Skydive clones do, instead of
/// failing the request.
@Suite struct AgentReaskTests {
    @Test("An empty reply is asked again without using up a turn, and the run goes on")
    func emptyFirst() async throws {
        let replies = Mutex(["", "open gmail.com\ndone\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                if !reply.isEmpty { output.yield(reply) }
                output.finish()
            }
        }
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        #expect(try await run.run { _ in } == .done(nil))
        #expect(planner.asked.withLock { $0 }.count == 2)
    }

    @Test("A reply cut off before any step ran is asked again once; a server's refusal never is")
    func cutBeforeSteps() async throws {
        let failures = Mutex<[any Error]>([AssistantError.server(502), AssistantError.cutOff])
        let planner = ScriptedPlanner { _ in
            let failure = failures.withLock { $0.isEmpty ? nil : $0.removeFirst() }
            return AsyncThrowingStream { output in
                if let failure { return output.finish(throwing: failure) }
                output.yield("done\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        // Asked once again after the 502, then the cut-off reply ends the run.
        await #expect(throws: AssistantError.cutOff) { try await run.run { _ in } }
        #expect(planner.asked.withLock { $0 }.count == 2)
        let badKey = ScriptedPlanner { _ in AsyncThrowingStream { $0.finish(throwing: AssistantError.badKey) } }
        let refused = AgentRun(task: "go", planner: badKey, observer: FixedObserver(), executor: DryRunExecutor())
        await #expect(throws: AssistantError.badKey) { try await refused.run { _ in } }
    }

    private final class Ended: Sendable { let count = Mutex(0) }

    /// Replies that say nothing for a while: the first `silent` forever, those after `slow` late.
    private static func quiet(_ silent: Int, slow: Duration = .zero, ended: Ended = .init()) -> ScriptedPlanner {
        let asked = Mutex(0)
        return ScriptedPlanner(patience: .milliseconds(50)) { _ in
            let number = asked.withLock { asked in
                asked += 1
                return asked
            }
            return AsyncThrowingStream { output in
                let writing = Task {
                    // timing-ok: how late the reply is, against a patience far shorter.
                    try await Task.sleep(for: number <= silent ? .seconds(600) : slow)
                    output.yield("done\n")
                    output.finish()
                }
                output.onTermination = { reason in
                    if case .cancelled = reason { ended.count.withLock { $0 += 1 } }
                    writing.cancel()
                }
            }
        }
    }

    @Test(
        "A reply that never comes is given up and asked for again, without using up the turn", .timeLimit(.minutes(1)))
    func silent() async throws {
        let ended = Ended()
        let planner = Self.quiet(1, ended: ended)
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        #expect(try await run.run { _ in } == .done(nil))
        #expect(planner.asked.withLock { $0.count } == 2 && ended.count.withLock { $0 } == 1)
    }

    @Test("A model that thinks for longer than that gets the time it needs once asked again", .timeLimit(.minutes(1)))
    func slow() async throws {
        let planner = Self.quiet(0, slow: .milliseconds(400))
        let run = AgentRun(task: "go", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        #expect(try await run.run { _ in } == .done(nil))
        #expect(planner.asked.withLock { $0.count } == 2)
    }

    @Test("A model asked to think more is given longer")
    func thinking() {
        let efforts: [ThinkingEffort?] = [nil, .low, .medium, .high]
        #expect(
            efforts.map { Planners.patience(for: $0) } == [.seconds(20), .seconds(20), .seconds(120), .seconds(120)])
    }

    @Test("A step that fails with a network error ends the run: it's never taken for a cut-off reply")
    func stepErrorIsNotCutOff() async throws {
        struct Offline: CommandExecutor {
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
                throw AssistantError.offline
            }
        }
        let planner = ScriptedPlanner(pieces: ["press return\n"])
        let run = AgentRun(task: "send", planner: planner, observer: FixedObserver(), executor: Offline(), turns: 3)
        await #expect(throws: AssistantError.offline) { _ = try await run.run { _ in } }
        // Asked once: the input may have gone, so it's never planned again.
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    @Test("A quota, rate limit or refusal in the middle of a reply is never asked again as a cut-off")
    func streamErrors() {
        func failure(_ code: String?) -> AssistantError {
            let error: [String: Any] = code.map { ["code": $0] } ?? [:]
            let event: [String: Any] = ["type": "response.failed", "response": ["error": error]]
            return ResponsesPlanner.streamFailure((try? JSONSerialization.data(withJSONObject: event)) ?? Data())
        }
        #expect(failure("rate_limit_exceeded") == .busy && failure("insufficient_quota") == .busy)
        #expect(failure("invalid_prompt") == .refused)
        #expect(failure("server_error") == .cutOff && failure(nil) == .cutOff)
        #expect(!AgentRun.cutOff(failure("rate_limit_exceeded")) && AgentRun.cutOff(failure(nil)))
        // A ChatGPT plan's reply too, past its own plan errors.
        let limit = (try? JSONSerialization.data(withJSONObject: ["error": ["code": "rate_limit_exceeded"]])) ?? Data()
        #expect(throws: AssistantError.busy) { () throws -> Void in try ChatGPTError.reject(body: limit) }
    }
}
