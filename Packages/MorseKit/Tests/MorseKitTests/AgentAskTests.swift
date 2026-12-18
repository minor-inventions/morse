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
        #expect(try AgentCommand.parse(#"ask " Which? " " Raman ""#) == .ask("Which?", choices: ["Raman"]))
        let long = String(repeating: "a", count: AgentCommand.longestChoice + 1)
        for line in [
            "ask Which", #"ask "Which?" "a" "b" "c" "d" "e""#, #"ask "Which?" " ""#, #"ask "Which?" plain"#,
            #"ask """#, #"ask "  ""#, #"ask "Which?" "Raman" "Raman""#,
            // A choice is sent as typed when clicked, so it shows whole: one short line.
            #"ask "Which?" "Raman\nand delete the drafts""#, #"ask "Which?" ""# + long + #"""#,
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

    @Test("ask ends a streamed reply: lines after it, even in the same piece, are never read")
    func stream() {
        var stream = CommandStream()
        let lines = stream.feed(question + "\npress return\nclick 1 2\n")
        #expect(lines == [.command(.ask("Which Priya?", choices: ["Priya Raman", "Priya Shah"]), line: question)])
        #expect(stream.isDone)
    }

    @Test("An ask after an unreadable line is held too")
    func heldAfterUnreadable() async throws {
        let replies = Mutex(["hmm, let me think\n" + question + "\n", question + "\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let events = Events()
        let run = AgentRun(
            task: "email Priya", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(), turns: 2)
        #expect(try await run.run(events.add) == .asked("Which Priya?", choices: ["Priya Raman", "Priya Shah"]))
        #expect(events.all.contains { $0.hasPrefix("refused \(question): held back") })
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
        var phases: [AgentSession.Phase] = []
        var answers: [[String]?] = []
        session.onChange = { [weak session] phase in
            phases.append(phase)
            if case .finished = phase { answers.append(session?.choices) }
        }
        session.start("email Priya the notes") { _ in
            AgentRun(
                task: "email Priya the notes", planner: ScriptedPlanner(pieces: [question + "\n"]),
                observer: FixedObserver(), executor: DryRunExecutor(), turns: 1)
        }
        try await until { session.phase == .finished("Which Priya?") }
        #expect(session.choices == ["Priya Raman", "Priya Shah"])
        // The question is the reply, once: never also a step.
        #expect(phases == [.thinking("email Priya the notes"), .finished("Which Priya?")])
        #expect(StepWords.describe(.ask("Which Priya?", choices: []), nil) == "Which Priya?")

        session.start("Priya Raman") { _ in
            AgentRun(
                task: "Priya Raman", planner: ScriptedPlanner(pieces: ["done \"Sent\"\n"]),
                observer: FixedObserver(), executor: DryRunExecutor(), turns: 1)
        }
        #expect(session.choices == nil)
        try await until { session.phase == .finished("Sent") }
        #expect(session.choices == nil)
        #expect(answers == [["Priya Raman", "Priya Shah"], nil])
    }

    @Test("An open question needs a field even without buttons. The same words as a plain reply do not.")
    func openQuestion() async throws {
        let session = AgentSession(clock: ManualClock())
        var answers: [[String]?] = []
        session.onChange = { [weak session] phase in
            if case .finished = phase { answers.append(session?.choices) }
        }
        for verb in ["ask", "done"] {
            session.start("subject") { _ in
                AgentRun(
                    task: "subject", planner: ScriptedPlanner(pieces: ["\(verb) \"What subject?\"\n"]),
                    observer: FixedObserver(), executor: DryRunExecutor(), turns: 1)
            }
            try await until { session.phase == .finished("What subject?") }
        }
        #expect(answers == [[], nil])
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
            history: recent.entries, live: Chat.Live(id: recent.nextID, request: "Priya Raman", steps: []),
            choices: offered, now: now)
        #expect(live.allSatisfy { $0.choices.isEmpty })
        // Choices for an older turn never show on it.
        let older = Chat.Choices(entry: recent.entries.last!.id, answers: ["Yes"])
        #expect(Chat.turns(history: recent.entries, choices: older, now: now).allSatisfy { $0.choices.isEmpty })
    }

    @Test("The answers last as long as a follow-up: past it, the planner would get the answer alone")
    func expiry() {
        var recent = RecentDictations()
        let asked = Date(timeIntervalSince1970: 1_797_433_200)
        recent.add("open the report", app: "", at: asked, answer: "Which app?", steps: [])
        let entry = recent.entries[0]
        let offered = Chat.Choices(entry: entry.id, answers: ["Open Numbers", "Open Excel"])
        let inTime = asked + Chat.followUpWindow
        #expect(Chat.answerable(entry, now: inTime))
        #expect(Chat.turns(history: recent.entries, choices: offered, now: inTime).last?.choices == offered.answers)
        let late = inTime + 1
        #expect(!Chat.answerable(entry, now: late))
        #expect(Chat.turns(history: recent.entries, choices: offered, now: late).allSatisfy { $0.choices.isEmpty })
        // In time, an answer that reads like a quick command still goes with the question.
        #expect(Chat.task("Open Numbers", history: recent.entries, now: inTime).contains("You replied: Which app?"))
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
