import Foundation
import MorseModels
import MorseShell
import Synchronization
import Testing

@testable import MorseDo

@MainActor
@Suite struct AgentReplyTests {
    /// Hold the first command in flight until the user has sent both replies.
    private final class Paused: CommandExecutor {
        let clock = ManualClock()
        let ran = Mutex<[AgentCommand]>([])
        let directOpens = Mutex<[Bool]>([])
        let paused: AgentCommand
        var isLive: Bool { true }

        init(_ paused: AgentCommand = .focus(1)) { self.paused = paused }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            if paused == command { try await clock.sleep(for: .seconds(1)) }
            if case .open = command { directOpens.withLock { $0.append(QuickCommand.opening) } }
            ran.withLock { $0.append(command) }
            return "ran"
        }
    }

    @Test("A slow request shows waiting only until the first response arrives")
    func responseDelay() async throws {
        let timer = ManualClock()
        let session = AgentSession(clock: ManualClock(), responseClock: timer)
        let (lines, writer) = AsyncThrowingStream<String, any Error>.makeStream()
        defer {
            writer.finish()
            session.dismiss()
        }
        let planner = ScriptedPlanner { _ in lines }
        session.start("check") { _ in
            AgentRun(task: "check", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        }
        #expect(session.displayedProgress == .thinking)
        try await timer.waitForTimers()
        timer.advance(by: .seconds(2))
        #expect(session.displayedProgress == .thinking)
        timer.advance(by: .seconds(1))
        for _ in 0..<500 where !session.waitingForResponse {
            try await Task.sleep(for: .milliseconds(5))  // timing-ok: bounded wait for the timer task
        }
        #expect(session.displayedProgress == .waiting)
        #expect(session.chatProgress == nil)
        writer.yield("say \"Ready\"\n")
        for _ in 0..<500 where session.waitingForResponse {
            try await Task.sleep(for: .milliseconds(5))  // timing-ok: bounded wait for the first token
        }
        #expect(!session.waitingForResponse)
        writer.yield("done \"Ready\"\n")
        writer.finish()
        try await finished(session)
        #expect(session.displayedProgress == nil)
    }

    @Test("A correction waits for the current action, drops the buffered plan and keeps both user turns")
    func duringAction() async throws {
        let session = AgentSession(clock: ManualClock())
        let observer = FixedObserver()
        let executor = Paused()
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.corrections.isEmpty ? "focus #1\npress return\ndone\n" : "done \"Updated\"\n")
                output.finish()
            }
        }
        session.start("pick a flight") { _ in
            AgentRun(task: "pick a flight", planner: planner, observer: observer, executor: executor)
        }
        let id = try #require(session.runningID)
        try await executor.clock.waitForTimers()
        #expect(session.reply("use the 2pm one", to: id))
        #expect(session.reply("window seat", to: id))
        #expect(planner.asked.withLock { $0.count } == 1)
        executor.clock.advance(by: .seconds(1))
        try await finished(session)
        #expect(session.phase == .finished("Updated"))
        #expect(executor.ran.withLock { $0 } == [.focus(1), .done("Updated")])
        #expect(observer.looks.withLock { $0 } == 2)
        let turns = planner.asked.withLock { $0 }
        #expect(turns.map(\.corrections) == [[], ["use the 2pm one", "window seat"]])
        #expect(turns.last?.text.contains("turn 1: focus #1") == true)
        #expect(turns.last?.text.contains("pick a flight") == true)
    }

    @Test("Once Morse is giving the answer, a late reply stays a draft even if another run starts")
    func finishing() async throws {
        let session = AgentSession(clock: ManualClock())
        let executor = Paused(.done("Booked"))
        let planner = ScriptedPlanner(pieces: ["done \"Booked\"\n"])
        session.start("book") { _ in
            AgentRun(task: "book", planner: planner, observer: FixedObserver(), executor: executor)
        }
        let id = try #require(session.runningID)
        try await executor.clock.waitForTimers()
        #expect(!session.reply("use the later flight", to: id))
        executor.clock.advance(by: .seconds(1))
        try await finished(session)
        #expect(session.phase == .finished("Booked"))
        #expect(!session.reply("too late", to: id))
        session.start("next") { _ in
            AgentRun(task: "next", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        }
        #expect(!session.reply("old draft", to: id))
        try await finished(session)
        #expect(planner.asked.withLock { $0.map(\.corrections) } == [[], []])
    }

    @Test("A reply wakes a stalled planner without waiting for another token")
    func whileThinking() async throws {
        let session = AgentSession(clock: ManualClock())
        let (stalled, writer) = AsyncThrowingStream<String, any Error>.makeStream()
        defer { writer.finish() }
        let planner = ScriptedPlanner { turn in
            if turn.corrections.isEmpty { return stalled }
            return AsyncThrowingStream { output in
                output.yield("done \"Replanned\"")
                output.finish()
            }
        }
        session.start("find the draft") { _ in
            AgentRun(task: "find the draft", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        }
        let id = try #require(session.runningID)
        for _ in 0..<500 where planner.asked.withLock({ $0.isEmpty }) {
            try await Task.sleep(for: .milliseconds(5))  // timing-ok: capped wait for the first request
        }
        try #require(planner.asked.withLock { $0.count } == 1)
        session.completed(.type("An earlier draft"), on: nil)
        #expect(session.chatProgress != nil)
        #expect(session.reply("use Outlook", to: id))
        #expect(session.phase == .thinking("use Outlook"))
        #expect(session.chatProgress == nil)
        try await finished(session)
        #expect(session.phase == .finished("Replanned"))
        #expect(planner.asked.withLock { $0.last?.corrections } == ["use Outlook"])
    }

    @Test("Esc twice stops a run with a pending correction and the next run starts clean")
    func escape() async throws {
        let executor = Paused()
        let session = AgentSession(clock: ManualClock())
        let planner = ScriptedPlanner(pieces: ["focus #1\npress return\ndone\n"])
        session.start("pick") { _ in
            AgentRun(task: "pick", planner: planner, observer: FixedObserver(), executor: executor)
        }
        try await executor.clock.waitForTimers()
        let id = try #require(session.runningID)
        #expect(session.reply("change seats", to: id))
        session.escape()
        #expect(session.escapeArmed)
        session.escape()
        #expect(session.phase == .stopped("Stopped"))
        session.start("next") { _ in
            AgentRun(task: "next", planner: planner, observer: FixedObserver(), executor: DryRunExecutor())
        }
        try await finished(session)
        #expect(executor.ran.withLock { $0.isEmpty })
        #expect(planner.asked.withLock { $0.map(\.corrections) } == [[], []])
    }

    @Test("A correction stops a local open and stays in the composer for explicit resubmission")
    func localCorrection() async throws {
        let session = AgentSession(clock: ManualClock())
        let target = try #require(QuickCommand.target("open Calculator"))
        let executor = Paused(.open(target))
        session.start("open Calculator") { _ in
            AgentRun(task: "open Calculator", planner: nil, observer: FixedObserver(), executor: executor)
        }
        try await executor.clock.waitForTimers()
        let id = try #require(session.runningID)
        var draft = Chat.Draft()
        draft.edit("Use Calendar", during: id)
        guard !session.reply(draft.text, to: id) else { Issue.record("Correction consumed"); return }
        draft.tooLate()
        #expect(draft.text == "Use Calendar" && draft.late && draft.destination == .newRequest)
        #expect(session.runningID == nil)
        #expect(executor.clock.waiting == 0)
        #expect(executor.ran.withLock { $0.isEmpty })
    }

    @Test("A correction to a quick open carries forward, with no correction text in the timing log")
    func quick() async throws {
        let session = AgentSession(clock: ManualClock())
        let target = try #require(QuickCommand.target("open gmail"))
        let executor = Paused(.open(target))
        let log = StepLog(url: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: log.url) }
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.text.contains("open \"Outlook\"") ? "done \"Use Outlook\"" : "open \"Outlook\"")
                output.finish()
            }
        }
        session.start("open gmail") { _ in
            AgentRun(
                task: "open gmail", planner: planner, observer: FixedObserver(), executor: executor,
                turns: 2, log: log)
        }
        try await executor.clock.waitForTimers()
        let id = try #require(session.runningID)
        #expect(!session.reply("   ", to: id))
        #expect(session.reply("Use Outlook", to: id))
        executor.clock.advance(by: .seconds(1))
        try await finished(session)
        let turns = planner.asked.withLock { $0 }
        #expect(turns.map(\.corrections) == [["Use Outlook"], ["Use Outlook"]])
        #expect(turns.first?.text.contains("mail.google.com") == true)
        #expect(executor.directOpens.withLock { $0 } == [true, false])
        #expect(session.phase == .finished("Use Outlook"))
        #expect(log.load().last?.step == .ended)
        let timings = try String(contentsOf: log.url, encoding: .utf8)
        #expect(!timings.contains("Outlook"))
    }

    private func finished(_ session: AgentSession) async throws {
        for _ in 0..<500 where session.phase.isRunning {
            try await Task.sleep(for: .milliseconds(5))  // timing-ok: capped wait for session events
        }
        try #require(!session.phase.isRunning)
    }
}
