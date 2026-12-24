import Foundation
import MorseContext
import Synchronization
import Testing

@testable import MorseDo

@Suite("done … when")
struct AgentExpectTests {
    private struct Background: CommandExecutor {
        let reachesBehind = true
        let isLive = true
        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "ran" }
    }

    /// Shows `AgentFixtures.observation`, titled by `titles` in turn (the last one stays).
    private final class Titles: Observer {
        let titles: [String?]
        let looks = Mutex(0)
        init(_ titles: [String?]) { self.titles = titles }
        func observe() async throws -> Sight {
            let look = looks.withLock { count in
                defer { count += 1 }
                return count
            }
            var sight = AgentFixtures.observation
            sight.window = titles[min(look, titles.count - 1)]
            return sight
        }
    }

    private static func planner(_ reply: String) -> ScriptedPlanner {
        ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("turn 1:") ? "done \"Checked\"\n" : reply)
                output.finish()
            }
        }
    }

    @Test("The words come after when, with at least 3 letters")
    func words() {
        #expect(Expectation.words(in: #"done "Saved" when "Draft saved""#) == "Draft saved")
        let curly = #"done "Saved Jo’s draft with “call back Monday” in it." when "saved""#
        #expect(Expectation.words(in: curly) == "saved")
        #expect(Expectation.words(in: #"done when "Draft saved""#) == "Draft saved")
        #expect(Expectation.words(in: #"done "Saved""#) == nil)
        #expect(Expectation.words(in: #"done "Saved" when "ok""#) == nil)
        #expect(Expectation.words(in: #"press #2 when "Draft saved""#) == nil)
    }

    @Test("The title, a label or a field's value shows the words; a secure field never does")
    func shows() {
        var sight = AgentFixtures.observation
        #expect(Expectation.shows("APPLE.com", in: sight))
        #expect(Expectation.shows("back", in: sight))
        #expect(!Expectation.shows("Draft saved", in: sight))
        sight.window = "Draft saved: Ada"
        #expect(Expectation.shows("draft saved", in: sight))
        for failure in ["Draft not saved", "Couldn't save: draft saved elsewhere", "Error: draft saved?"] {
            sight.window = failure
            #expect(!Expectation.shows("draft saved", in: sight))
        }
        sight.controls[2] = AppControl(
            number: 3, role: "secure text field", label: nil, value: "hunter2", frame: .zero, secure: true)
        #expect(!Expectation.shows("hunter2", in: sight))
    }

    @Test("When the words show on the next look, the run ends without asking again")
    func finishes() async throws {
        let observer = Titles(["Form", "Draft saved: Ada"])
        let planner = Self.planner("press #2\ndone \"Saved\" when \"Draft saved\"\n")
        let run = AgentRun(task: "Save", planner: planner, observer: observer, executor: Background(), turns: 2)
        #expect(try await run.run { _ in } == .done("Saved"))
        #expect(planner.asked.withLock { $0.count } == 1)
        #expect(observer.looks.withLock { $0 } == 2)
    }

    @Test("When the words don't show, the planner sees the new screen and hears so")
    func asksAgain() async throws {
        let planner = Self.planner("press #2\ndone \"Saved\" when \"Draft saved\"\n")
        let run = AgentRun(
            task: "Save", planner: planner, observer: Titles(["Form"]), executor: Background(), turns: 2)
        #expect(try await run.run { _ in } == .done("Checked"))
        let text = try #require(planner.asked.withLock { $0.last?.text })
        #expect(planner.asked.withLock { $0.count } == 2)
        #expect(text.contains(#"Morse looked for "Draft saved" and didn't see it"#))
    }

    @Test("Words already showing before the steps prove nothing")
    func alreadyShowing() async throws {
        let planner = Self.planner("press #2\ndone \"Back\" when \"Back\"\n")
        let run = AgentRun(
            task: "Go back", planner: planner, observer: Titles(["Form"]), executor: Background(), turns: 2)
        #expect(try await run.run { _ in } == .done("Checked"))
        #expect(planner.asked.withLock { $0.count } == 2)
    }
}
