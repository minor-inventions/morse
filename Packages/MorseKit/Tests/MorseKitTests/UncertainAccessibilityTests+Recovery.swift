import ApplicationServices
import Synchronization
import Testing

@testable import MorseDo

extension UncertainAccessibilityTests {
    @Test("A failed focus tells the planner whether the selection may have changed", arguments: [true, false])
    func focusHistory(uncertain: Bool) async throws {
        let app = FakeApp(answers: [.focus: uncertain ? .cannotComplete : .illegalArgument], dropped: [.focus])
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "ask \"Which field?\"\n" : "type #3 \"Sam\"\npress #1\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "Type Sam", planner: planner, observer: app, executor: app.executor, turns: 2)
        #expect(try await run.run { _ in } == .asked("Which field?", choices: []))
        #expect(app.posted == ["focus"])
        let next = try #require(planner.asked.withLock { $0.last?.text })
        let result =
            uncertain
            ? "only focus or selection may have changed, no text entered: \(Self.focus(3).reason)"
            : "refused: #3 can't take focus"
        #expect(next.contains("turn 1: type #3 \"Sam\" (\(result))"))
    }

    @Test("An uncertain non-message action still needs a fresh look and another countdown")
    func anotherCountdown() async throws {
        let app = FakeApp(answers: [.press: .cannotComplete])
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 2:") ? "done\n" : "press #1\npress #1\ntype #3 \"Sam\"\n")
                output.finish()
            }
        }
        let run = AgentRun(task: "Delete it", planner: planner, observer: app, executor: app.executor, turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        let step: [FakeApp.Call] = [.look, .countdown, .press, .settle]
        #expect(app.calls(Set(step)) == step + step + [.look])
        #expect(app.posted == ["press", "press"])
        let told = planner.asked.withLock { $0.map(\.text) }
        let outcome = "input may have landed in whole or in part, check before repeating"
        #expect(told.count == 3 && told[1].contains("turn 1: press #1 (\(outcome): \(Self.pressed.reason))"))
    }

    @Test("A stop during an uncertain Delete ends the run there")
    func stoppedDelete() async {
        let app = FakeApp(answers: [.press: .cannotComplete], .stop, during: .press)
        let planner = ScriptedPlanner(pieces: ["press #1\n", "press #1\n"])
        let run = AgentRun(task: "Delete it", planner: planner, observer: app, executor: app.executor, turns: 3)
        await #expect(throws: CancellationError.self) { try await Task { try await run.run { _ in } }.value }
        #expect(app.posted == ["press"] && app.calls([.look]) == [.look])
    }
}
