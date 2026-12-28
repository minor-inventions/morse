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
        let value = Mutex("")
        let checks = Mutex(0)
        let checkClock = ManualClock()

        func observe() async throws -> Sight {
            looks.withLock { $0 += 1 }
            var sight = sessionSight
            sight.controls.append(
                .init(
                    number: 1, role: "text field", label: "Subject",
                    value: value.withLock { $0 }, frame: .zero))
            sight.pid = 42
            sight.window = "Draft"
            sight.resumeWindow = .init(pid: 42, id: id.withLock { $0 }, bounds: .zero)
            return sight
        }

        func check() async throws {
            if checks.withLock({
                $0 += 1; return $0
            }) == 2 {
                try await checkClock.sleep(for: .seconds(1))
            }
        }
    }

    private final class Hands: CommandExecutor {
        let clock = ManualClock()
        let ran = Mutex<[AgentCommand]>([])
        let uncertain: Bool
        var isLive: Bool { true }

        init(uncertain: Bool) { self.uncertain = uncertain }

        func verifies(_ command: AgentCommand, on observation: Sight) -> Bool {
            if case .typeInto = command { return true }
            return false
        }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            ran.withLock { $0.append(command) }
            if command == .focus(1) || command == .typeInto(1, "private") {
                try await clock.sleep(for: .seconds(1))
                if uncertain { throw StepRefusal("unknown", inputPosted: true) }
            }
            return "ran"
        }
    }

    @Test("Movement cancels a countdown and a fresh plan starts at three again")
    func movedDuringCountdown() async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        defer { session.dismiss() }
        let hands = SessionHands()
        var sight = try await Window().observe()
        sight.controls = [.init(number: 3, role: "button", label: "Delete", value: nil, frame: .zero)]
        let planner = ScriptedPlanner(pieces: ["press #3\ndone\n"])
        session.start("delete") { hooks in
            let gate = SafetyGate(decisions: Decisions(model: nil))
            return AgentRun(
                task: "delete", planner: planner, observer: FixedObserver(sight),
                executor: GatedExecutor(hands, gate: gate, confirm: hooks.confirm), turns: 1)
        }
        let first = AgentSession.Phase.confirming(.init(target: "Delete", remaining: 3, app: "Mail"))
        try await awaitSession { session.phase == first }
        try await clock.waitForTimers()
        clock.advance(by: .seconds(1))
        try await awaitSession { session.phase == .confirming(.init(target: "Delete", remaining: 2, app: "Mail")) }
        session.pointerMoved()
        #expect(session.pointer == .waiting)
        try await clock.waitForTimers()
        clock.advance(by: .seconds(1))
        try await awaitSession { session.phase == first }
        #expect(planner.asked.withLock { $0.count } == 2)
        session.escape()
        #expect(hands.lines.withLock { $0.isEmpty })
        #expect(!session.phase.isRunning)
    }

    @Test(
        "Pointer motion replaces the turn after quiet, preserving progress",
        arguments: ["resume", "changed", "partial", "repeat", "drag", "takeover", "stop", "correction"])
    func movement(_ scenario: String) async throws {
        let clock = ManualClock()
        let session = AgentSession(clock: clock)
        defer { session.dismiss() }
        let hands = Hands(uncertain: scenario == "partial")
        let window = Window()
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                if turn.text.contains("Pointer moved") {
                    switch scenario {
                    case "drag": output.yield("drag 1 2 3 4\n")
                    case "repeat": output.yield("focus #1\n")
                    default: output.yield("type \"next\"\ndone \"Updated\"\n")
                    }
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
        session.pointerMoved()
        try await clock.waitForTimers()
        clock.advance(by: .milliseconds(500))
        session.pointerMoved()
        hands.clock.advance(by: .seconds(1))
        clock.advance(by: .milliseconds(200))
        try await clock.waitForTimers()
        #expect(session.pointer == .waiting)
        #expect(window.looks.withLock { $0 } == 1)
        if scenario == "changed" { window.id.withLock { $0 = 2 } }
        if scenario == "takeover" { session.takeOver() }
        if scenario == "stop" { #expect(session.reply("stop", to: id)) }
        if scenario == "correction" { #expect(session.reply("change it", to: id)) }
        clock.advance(by: .seconds(1))
        try await awaitSession { !session.phase.isRunning }
        #expect(session.pointer == nil)
        let stopped = scenario == "stop" || scenario == "takeover"
        #expect(window.looks.withLock { $0 } == (stopped ? 1 : 2))
        let continued = scenario == "resume" || scenario == "correction"
        let expected: [AgentCommand] = continued ? [.focus(1), .type("next"), .done("Updated")] : [.focus(1)]
        #expect(hands.ran.withLock { $0 } == expected)
        let turns = planner.asked.withLock { $0 }
        #expect(turns.count == (continued || scenario == "repeat" || scenario == "drag" ? 2 : 1))
        if scenario == "drag" {
            #expect(
                session.phase == .finished("I paused before dragging. Can you check the destination and ask again?"))
        }
        if continued { #expect(turns.last?.text.contains("turn 1: focus #1") == true) }
        if scenario == "correction" { #expect(turns.last?.corrections == ["change it"]) }
        if scenario == "takeover" { #expect(session.phase == .stopped("You took over")) }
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
        #expect(
            session.displayedProgress
                == .caption("Paused · No step verified yet. Remaining steps unknown. Type resume or stop."))
        #expect(session.interrupt("stop", to: id) == true)
        #expect(session.interrupt("resume", to: id) == nil)
        #expect(session.phase == .stopped("Stopped"))
        #expect(window.looks.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.count } == 1)
    }

    @Test("Resume requires a new send review", arguments: ["resume", "edit", "stop", "correct"])
    func review(_ scenario: String) async throws {
        let session = AgentSession(clock: ManualClock())
        defer { session.dismiss() }
        let window = Window()
        let hands = SessionHands()
        let planner = ScriptedPlanner(pieces: ["press #3\ndone\n"])
        session.start("send it") { hooks in
            let gate = SafetyGate(decisions: Decisions(model: nil), targets: MacTargets())
            return AgentRun(
                task: "send it", planner: planner, observer: window,
                executor: GatedExecutor(hands, gate: gate, confirm: hooks.confirm))
        }
        try await awaitSession { session.pendingReview != nil }
        let old = try #require(session.pendingReview?.id)
        let id = try #require(session.runningID)
        #expect(session.reply("pause", to: id))
        #expect(!session.approve(old))
        #expect(!session.reply("send it anyway", to: id))
        #expect(session.reply("What’s left?", to: id))
        #expect(window.looks.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.count } == 1)
        if scenario == "edit" { window.value.withLock { $0 = "changed" } }
        if scenario == "stop" {
            #expect(session.reply("stop", to: id))
            #expect(!session.reply("resume", to: id))
        } else {
            #expect(session.reply("resume", to: id))
        }
        try await awaitSession { session.pendingReview != nil || !session.phase.isRunning }
        if scenario == "edit" || scenario == "stop" {
            #expect(!session.phase.isRunning)
            #expect(planner.asked.withLock { $0.count } == 1)
            #expect(hands.lines.withLock { $0.isEmpty })
            return
        }
        if scenario == "correct" {
            let interrupted = try #require(session.pendingReview?.id)
            #expect(session.reply("use another account", to: id))
            #expect(!session.approve(interrupted))
            try await awaitSession { session.pendingReview != nil }
            #expect(planner.asked.withLock { $0.last?.corrections } == ["use another account"])
        }
        #expect(!session.approve(old))
        #expect(hands.lines.withLock { $0.isEmpty })
        let fresh = try #require(session.pendingReview?.id)
        #expect(session.approve(fresh))
        try await awaitSession { !session.phase.isRunning }
        #expect(hands.lines.withLock { $0 } == ["submit"])
    }

    @Test(
        "Only verified input counts, and neither a pause nor a correction replays a possible write",
        arguments: ["verified", "possible", "correct"])
    func write(_ scenario: String) async throws {
        let session = AgentSession(clock: ManualClock())
        defer { session.dismiss() }
        let hands = Hands(uncertain: scenario != "verified")
        let window = Window()
        let planner = ScriptedPlanner(pieces: ["type #1 \"private\"\ndone\n"])
        session.start("edit") { _ in
            AgentRun(task: "edit", planner: planner, observer: window, executor: hands)
        }
        let id = try #require(session.runningID)
        try await hands.clock.waitForTimers()
        #expect(session.reply(scenario == "correct" ? "try again" : "pause", to: id))
        hands.clock.advance(by: .seconds(1))
        if scenario != "correct" {
            let summary =
                scenario == "verified"
                ? "Last verified: text entered in field #1. Remaining steps unknown."
                : "No step verified yet. An action may have happened. Remaining steps unknown."
            try await awaitSession { session.replies?.summary == summary }
            #expect(session.reply("what's left?", to: id))
            #expect(session.displayedProgress == .caption("Paused · \(summary) Type resume or stop."))
            #expect(window.looks.withLock { $0 } == 1)
            #expect(planner.asked.withLock { $0.count } == 1)
            #expect(session.reply("resume", to: id))
        }
        try await awaitSession { !session.phase.isRunning }
        #expect(planner.asked.withLock { $0.count } == (scenario == "verified" ? 2 : 1))
        #expect(hands.ran.withLock { $0 } == [.typeInto(1, "private")])
    }

    @Test("Workflow progress excludes the query and a paused check must be repeated", arguments: [true, false])
    func workflow(stop: Bool) async throws {
        let definition = try #require(Workflow(apps: ["Notes", "Calendar"], site: "github"))
        let replay = try #require(definition.bind(query: "private"))
        let session = AgentSession(clock: ManualClock())
        defer { session.dismiss() }
        let window = Window()
        let hands = Hands(uncertain: false)
        session.start("Run workflow") { _ in
            AgentRun(task: "Run workflow", planner: nil, observer: window, executor: hands, workflow: replay)
        }
        let id = try #require(session.runningID)
        try await window.checkClock.waitForTimers()
        #expect(session.reply("pause", to: id))
        window.checkClock.advance(by: .seconds(1))
        for question in ["What’s left?", "status", "what's left"] {
            #expect(session.reply(question, to: id))
            #expect(
                session.displayedProgress
                    == .caption(
                        "Paused · Opened: Notes. Still unconfirmed: Calendar, web search. Type resume or stop."))
        }
        #expect(!session.reply("continue", to: id))
        #expect(window.checks.withLock { $0 } == 2)
        #expect(hands.ran.withLock { $0 } == [.open(.app("Notes"))])
        #expect(session.reply(stop ? "stop" : "resume", to: id))
        try await awaitSession { !session.phase.isRunning }
        #expect(!session.reply("resume", to: id))
        #expect(window.looks.withLock { $0 } == 0)
        #expect(window.checks.withLock { $0 } == (stop ? 2 : 4))
        #expect(hands.ran.withLock { $0 } == replay.targets.prefix(stop ? 1 : 3).map(AgentCommand.open))
        #expect(replay.receipt.completed == !stop)
    }

    @Test("Stopping before dispatch discards the workflow even if another run starts")
    func replacedWorkflow() async throws {
        let workflow = try #require(Workflow(apps: ["Notes"], site: nil)?.bind(query: nil))
        let session = AgentSession(clock: ManualClock())
        defer { session.dismiss() }
        let window = Window()
        let hands = Hands(uncertain: false)
        session.start("Run workflow") { _ in
            AgentRun(task: "Run workflow", planner: nil, observer: window, executor: hands, workflow: workflow)
        }
        let first = try #require(session.runningID)
        #expect(session.reply("pause", to: first))
        #expect(session.reply("what’s left?", to: first))
        #expect(
            session.displayedProgress
                == .caption(
                    "Paused · Opened: none. Still unconfirmed: Notes. Type resume or stop."))
        #expect(session.reply("stop", to: first))
        let planner = ScriptedPlanner(pieces: ["done \"OK\"\n"])
        session.start("inspect") { _ in
            AgentRun(task: "inspect", planner: planner, observer: window, executor: DryRunExecutor())
        }
        #expect(!session.reply("resume", to: first))
        try await awaitSession { !session.phase.isRunning }
        #expect(window.checks.withLock { $0 } == 0)
        #expect(hands.ran.withLock { $0.isEmpty })
        #expect(!workflow.receipt.completed)
    }
}
