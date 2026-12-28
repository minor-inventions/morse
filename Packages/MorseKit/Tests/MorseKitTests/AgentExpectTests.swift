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
        let loading: Bool
        let change: @Sendable (inout Sight) -> Void
        let looks = Mutex(0)
        init(_ titles: [String?], loading: Bool = false, change: @escaping @Sendable (inout Sight) -> Void = { _ in }) {
            self.titles = titles
            self.loading = loading
            self.change = change
        }
        func waitForPage(after seen: Sight) async -> PageLoad.Waited? {
            loading ? .init(took: .zero, loaded: false) : nil
        }
        func observe() async throws -> Sight {
            let look = looks.withLock { count in
                defer { count += 1 }
                return count
            }
            var sight = AgentFixtures.observation
            sight.window = titles[min(look, titles.count - 1)]
            if look > 0 { change(&sight) }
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

    @Test("A field mentioning the result or a control with a conflicting value isn't proof")
    func unrelatedControl() {
        var sight = AgentFixtures.observation
        sight.controls = [
            AppControl(number: 1, role: "text field", label: "Address", value: "example.org/saved", frame: .zero),
            AppControl(number: 2, role: "checkbox", label: "Saved", value: "off", frame: .zero),
            AppControl(number: 3, role: "text field", label: "Status", value: "Previously saved", frame: .zero),
        ]
        #expect(!Expectation.shows("Saved", in: sight))
    }

    @Test(
        "A clear new status after Unsaved needs no extra call",
        arguments: ["Saved", "All changes saved.", "Draft saved: Notes"])
    func clearStatus(_ title: String) async throws {
        let planner = Self.planner("press #2\ndone \"Saved\" when \"saved\"\n")
        let run = AgentRun(
            task: "Save", planner: planner, observer: Titles(["Unsaved", title]), executor: Background(), turns: 2)
        #expect(try await run.run { _ in } == .done("Saved"))
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    @Test(
        "Ambiguous results need the new screen",
        arguments: [
            "Unsaved", "Saved searches", "Saved?", "Will be saved", "Saved (pending sync)", "Never saved",
            "Saved…", "Saved: No", "Saved: waiting for confirmation",
        ])
    func ambiguous(_ title: String) async throws {
        try await checkAgain(Titles(["Form", title]))
    }

    @Test("A different target or unfinished load cannot confirm a result")
    func changedTarget() async throws {
        try await checkAgain(Titles(["Form", "Saved"], loading: true))
        try await checkAgain(Titles(["Form", "Saved"]) { $0.app = "Notes" })
        try await checkAgain(
            Titles(["Form", "Saved"]) {
                $0.settleWindow = CuaWindowRef(pid: 1, id: 2, bounds: .zero)
            })
    }

    private func checkAgain(_ observer: Titles) async throws {
        let planner = Self.planner("press #2\ndone \"Saved\" when \"Saved\"\n")
        let run = AgentRun(task: "Save", planner: planner, observer: observer, executor: Background(), turns: 2)
        #expect(try await run.run { _ in } == .done("Checked"))
        #expect(planner.asked.withLock { $0.count } == 2)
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
