import Foundation
import MorseCore
import Synchronization
import Testing

@testable import MorseDo
@testable import MorseShell

/// `ask`: a question only the user can answer, with choices the chat offers as buttons. It
/// ends the run like `done`, and the answer comes as the next request.
@MainActor
@Suite struct AgentAskTests {
    private let question = #"ask "Which Priya?" "Priya Raman" "Priya Shah""#

    @Test("ask reads a quoted question and up to 4 quoted choices, never a guess")
    func grammar() throws {
        #expect(try AgentCommand.parse(question) == .ask("Which Priya?", choices: ["Priya Raman", "Priya Shah"]))
        #expect(try AgentCommand.parse(#"ask "What subject?""#) == .ask("What subject?", choices: []))
        for line in [
            "ask Which", #"ask "Which?" "a" "b" "c" "d" "e""#, #"ask "Which?" " ""#, #"ask "Which?" plain"#,
            #"ask """#,
        ] {
            #expect(throws: LineError.self, "\(line)") { try AgentCommand.parse(line) }
        }
        #expect(!AgentCommand.ask("Which?", choices: []).acts)
        #expect(AgentCommand.ask("Which?", choices: []).verb == "ask")
    }

    @Test("ask ends the run with its question and choices; lines after it never run")
    func ends() async throws {
        let events = Events()
        let run = AgentRun(
            task: "email Priya the notes",
            planner: ScriptedPlanner(pieces: ["open \"https://mail.google.com\"\n", question + "\n", "press return\n"]),
            observer: FixedObserver(), executor: DryRunExecutor())
        #expect(try await run.run(events.add) == .asked("Which Priya?", choices: ["Priya Raman", "Priya Shah"]))
        #expect(events.all.filter { $0.hasPrefix("ran") }.count == 2)
        let asked = "ran \(question) → would ask: Which Priya? (choices: Priya Raman, Priya Shah)"
        #expect(events.all.last { $0.hasPrefix("ran") } == asked)
    }

    @Test("An ask after a wait is held, like done: Morse looks again before asking")
    func held() async throws {
        let replies = Mutex(["wait 300\n" + question + "\n", question + "\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let events = Events()
        let observer = FixedObserver()
        let run = AgentRun(
            task: "email Priya", planner: planner, observer: observer, executor: DryRunExecutor(), turns: 2)
        #expect(try await run.run(events.add) == .asked("Which Priya?", choices: ["Priya Raman", "Priya Shah"]))
        #expect(events.all.contains { $0.hasPrefix("refused \(question): held back") })
        #expect(observer.looks.withLock { $0 } == 2)
    }

    @Test("The session ends on the question, keeps its choices until the next request")
    func session() async throws {
        let session = AgentSession(clock: ManualClock())
        session.start("email Priya the notes") { _ in
            AgentRun(
                task: "email Priya the notes", planner: ScriptedPlanner(pieces: [question + "\n"]),
                observer: FixedObserver(), executor: DryRunExecutor(), turns: 1)
        }
        try await until { session.phase == .finished("Which Priya?") }
        #expect(session.choices == ["Priya Raman", "Priya Shah"])
        #expect(StepWords.describe(.ask("Which Priya?", choices: []), nil) == "Which Priya?")

        session.start("Priya Raman") { _ in
            AgentRun(
                task: "Priya Raman", planner: ScriptedPlanner(pieces: ["done \"Sent\"\n"]),
                observer: FixedObserver(), executor: DryRunExecutor(), turns: 1)
        }
        #expect(session.choices.isEmpty)
        try await until { session.phase == .finished("Sent") }
        #expect(session.choices.isEmpty)
    }

    @Test("The chat offers the choices on the newest turn only, and none while a request runs")
    func chat() {
        var recent = RecentDictations()
        let now = Date(timeIntervalSince1970: 1_797_433_200)
        recent.add("open gmail", app: "", at: now - 120, answer: "Opened Gmail.", steps: ["Opening mail.google.com"])
        recent.add("email Priya the notes", app: "", at: now - 60, answer: "Which Priya?", steps: [])
        recent.add("hello there", app: "Notes", at: now - 30)
        let asked = recent.entries.first { $0.text == "email Priya the notes" }!.id
        let offered = Chat.Choices(entry: asked, answers: ["Priya Raman", "Priya Shah"])

        // A dictation after the question doesn't take the buttons away.
        let turns = Chat.turns(history: recent.entries, choices: offered, now: now)
        #expect(turns.map(\.choices) == [[], ["Priya Raman", "Priya Shah"]])
        // A request under way: the question's buttons go.
        let live = Chat.turns(
            history: recent.entries, live: Chat.Live(request: "Priya Raman", steps: []), choices: offered, now: now)
        #expect(live.allSatisfy(\.choices.isEmpty))
        // Choices for an older turn never show on it.
        let older = Chat.Choices(entry: recent.entries.last!.id, answers: ["Yes"])
        #expect(Chat.turns(history: recent.entries, choices: older, now: now).allSatisfy(\.choices.isEmpty))
    }

    /// Waits (in real time, briefly) until `condition` holds on the main actor.
    private func until(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            // timing-ok: a capped poll for the session's own tasks to catch up; never a deadline.
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting")
    }
}
