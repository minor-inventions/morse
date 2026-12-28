import Foundation
import MorseDecide
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

@MainActor
@Suite struct AgentPauseTests {
    private final class Window: Observer {
        let looks = Mutex(0)
        let id = Mutex(1)

        func observe() async throws -> Sight {
            looks.withLock { $0 += 1 }
            var sight = sessionSight
            sight.pid = 42
            sight.window = "Draft"
            sight.resumeWindow = .init(pid: 42, id: id.withLock { $0 }, bounds: .zero)
            return sight
        }

        func check() async throws {}
    }

    private final class Hands: CommandExecutor {
        let clock = ManualClock()
        let ran = Mutex<[AgentCommand]>([])
        let uncertain: Bool
        var isLive: Bool { true }

        init(uncertain: Bool) { self.uncertain = uncertain }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            ran.withLock { $0.append(command) }
            if command == .focus(1) {
                try await clock.sleep(for: .seconds(1))
                if uncertain { throw StepRefusal("unknown", inputPosted: true) }
            }
            return "ran"
        }
    }

    @Test(
        "Pause drops buffered input and resumes only on fresh evidence",
        arguments: ["continue", "repeat", "changed", "uncertain", "stop"])
    func interruption(_ scenario: String) async throws {
        let session = AgentSession(clock: ManualClock())
        defer { session.dismiss() }
        let hands = Hands(uncertain: scenario == "uncertain")
        let window = Window()
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                if turn.text.contains("User resumed") {
                    output.yield(scenario == "repeat" ? "focus #1\n" : "type \"next\"\ndone \"Updated\"\n")
                } else {
                    output.yield("focus #1\npress return\ndone\n")
                }
                output.finish()
            }
        }
        session.start("edit") { _ in
            AgentRun(task: "edit", planner: planner, observer: window, executor: hands, turns: 1)
        }
        let id = try #require(session.runningID)
        try await hands.clock.waitForTimers()
        #expect(session.reply("pause", to: id))
        #expect(!session.reply("do it", to: id))
        hands.clock.advance(by: .seconds(1))
        if scenario != "uncertain" { try await awaitSession { session.firstAction != nil } }
        #expect(session.reply("status?", to: id))
        #expect(session.isPaused)
        #expect(window.looks.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.count } == 1)
        if scenario == "changed" { window.id.withLock { $0 = 2 } }
        if scenario == "stop" {
            #expect(session.requestStop(id))
            #expect(!session.reply("resume", to: id))
        } else {
            #expect(session.reply("resume", to: id))
        }
        try await awaitSession { !session.phase.isRunning }
        #expect(!session.isPaused)
        #expect(window.looks.withLock { $0 } == (scenario == "stop" ? 1 : 2))
        let turns = planner.asked.withLock { $0 }
        if ["continue", "repeat"].contains(scenario) {
            #expect(turns.count == 2)
            #expect(turns.last?.text.contains("turn 1: focus #1") == true)
            #expect(turns.last?.corrections.isEmpty == true)
        } else {
            #expect(turns.count == 1)
        }
        let expected: [AgentCommand] =
            scenario == "continue" ? [.focus(1), .type("next"), .done("Updated")] : [.focus(1)]
        if scenario == "continue" { #expect(session.phase == .finished("Updated")) }
        #expect(hands.ran.withLock { $0 } == expected)
    }

    @Test("Pause cancels a stalled response. Stop makes a late resume inert.")
    func stalled() async throws {
        let session = AgentSession(clock: ManualClock())
        let window = Window()
        let cancelled = Mutex(false)
        let (source, writer) = AsyncThrowingStream<String, any Error>.makeStream()
        writer.onTermination = { _ in cancelled.withLock { $0 = true } }
        defer {
            writer.finish()
            session.dismiss()
        }
        let planner = ScriptedPlanner { _ in source }
        session.start("inspect") { _ in
            AgentRun(task: "inspect", planner: planner, observer: window, executor: DryRunExecutor())
        }
        try await awaitSession { planner.asked.withLock { $0.count } == 1 }
        let id = try #require(session.runningID)
        #expect(session.interrupt("pause", to: id) == true)
        try await awaitSession { cancelled.withLock { $0 } }
        #expect(session.interrupt("status", to: id) == true)
        #expect(session.displayedProgress == .caption("Paused · Actions completed: 0. Type resume or stop."))
        #expect(session.interrupt("stop", to: id) == true)
        #expect(session.interrupt("resume", to: id) == nil)
        #expect(session.phase == .stopped("Stopped"))
        #expect(window.looks.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    @Test("Resume requires a new send review")
    func review() async throws {
        let session = AgentSession(clock: ManualClock())
        defer { session.dismiss() }
        let hands = SessionHands()
        let planner = ScriptedPlanner(pieces: ["press #3\ndone\n"])
        session.start("send it") { hooks in
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: MacTargets())
            return AgentRun(
                task: "send it", planner: planner, observer: Window(),
                executor: GatedExecutor(hands, gate: gate, confirm: hooks.confirm))
        }
        try await awaitSession { session.pendingReview != nil }
        let old = try #require(session.pendingReview?.id)
        let id = try #require(session.runningID)
        #expect(session.reply("pause", to: id))
        #expect(!session.approve(old))
        #expect(session.reply("resume", to: id))
        try await awaitSession { session.pendingReview != nil }
        #expect(!session.approve(old))
        #expect(hands.lines.withLock { $0.isEmpty })
        let fresh = try #require(session.pendingReview?.id)
        #expect(session.approve(fresh))
        try await awaitSession { !session.phase.isRunning }
        #expect(hands.lines.withLock { $0 } == ["submit"])
    }
}
