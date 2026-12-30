import Foundation
import MorseDecide
import MorseModels
import Synchronization
import Testing

@testable import MorseDo

/// What a run keeps of its timing (`StepLog`) and, for `just live-do`, of its lines (`LiveTrace`).
@Suite struct AgentTimingTests {
    @Test("Timings name steps and verbs only: never the task, a command's text or the screen")
    func timings() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = StepLog(url: folder.appendingPathComponent("steps.jsonl"))
        let run = AgentRun(
            task: "email my landlord",
            planner: ScriptedPlanner(pieces: ["type #1 \"rent is late\"\nopen \"mailto:x@y.z\"\ndone \"Sent\"\n"]),
            observer: FixedObserver(), executor: DryRunExecutor(), log: log)
        let events = Events()
        _ = try await run.run(events.add)
        let steps = log.load()
        // One clock reading each: what's printed and what's kept never disagree.
        let reported = steps.filter { $0.step != .firstLine && $0.step != .ended }
        #expect(Array(events.moments.withLock { $0 }.prefix(reported.count)) == reported.map(\.at))
        #expect(
            steps.map(\.step) == [.observe, .request, .firstToken, .firstLine, .command, .command, .command, .ended])
        #expect(steps.compactMap(\.verb) == ["type", "open", "done"])
        #expect(Set(steps.map(\.run)).count == 1 && steps.allSatisfy { !$0.live && $0.model == "scripted" })
        let text = try String(contentsOf: log.url, encoding: .utf8)
        for secret in ["landlord", "rent", "x@y.z", "Sent", "Safari", "Address", "apple.com"] {
            #expect(!text.contains(secret), "\(secret)")
        }
        let mode = try FileManager.default.attributesOfItem(atPath: log.url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test("A turn whose provider sent token counts keeps them, as numbers alone, merged from each event")
    func cacheCounts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = StepLog(url: folder.appendingPathComponent("steps.jsonl"))
        // Use the scripted planner's patience so a busy runner can't turn one reply into a retry.
        let planner = ScriptedPlanner { turn in
            .init {
                turn.cache?(TokenCounts(prompt: 4000, cached: 2304))
                turn.cache?(TokenCounts(prompt: 0, cached: 0, output: 90, thinking: 64))
                $0.yield("done\n")
                $0.finish()
            }
        }
        let run = AgentRun(
            task: "summarize the news", planner: planner, observer: FixedObserver(),
            executor: DryRunExecutor(),
            log: log)
        _ = try await run.run { _ in }
        #expect(planner.asked.withLock { $0.count } == 1)
        let counts = log.load().filter { $0.step == .tokens }
        #expect(counts.count == 1)
        #expect(counts.first?.prompt == 4000 && counts.first?.cached == 2304)
        #expect(counts.first?.output == 90 && counts.first?.thinking == 64)
        #expect(!(try String(contentsOf: log.url, encoding: .utf8)).contains("news"))
    }

    @Test("From a key's release, timings count from it: the transcript first, then the gate and countdown apart")
    func fromRelease() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = StepLog(url: folder.appendingPathComponent("steps.jsonl"))
        let gate = SafetyGate(decisions: Decisions(model: nil))
        let executor = GatedExecutor(DryRunExecutor(), gate: gate) { _ in true }
        let released = ContinuousClock.now - .milliseconds(400)
        let run = AgentRun(
            task: "send it", planner: ScriptedPlanner(pieces: ["press #2\ndone\n"]),
            observer: FixedObserver(AgentFixtures.observation), executor: executor, log: log, released: released)
        _ = try await run.run { _ in }
        let steps = log.load()
        #expect(
            steps.map(\.step) == [
                .transcribed, .observe, .request, .firstToken, .firstLine, .gate, .command, .gate, .command, .ended,
            ])
        // The transcript was ready when the run started, 400 ms after the release.
        #expect(steps[0].at >= 400 && steps.map(\.at) == steps.map(\.at).sorted())
        #expect(steps.filter { $0.step == .gate }.compactMap(\.verb) == ["press", "done"])
    }

    @Test("A countdown is its own timing, and the command's time leaves it out")
    func countdownApart() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = StepLog(url: folder.appendingPathComponent("steps.jsonl"))
        // Delete with nothing to ask still counts down.
        let gate = SafetyGate(decisions: Decisions(model: nil))
        let executor = GatedExecutor(DryRunExecutor(), gate: gate) { _ in
            // timing-ok: a lower bound only; a sleep never ends early.
            try? await Task.sleep(for: .milliseconds(300))
            return true
        }
        let run = AgentRun(
            task: "delete it", planner: ScriptedPlanner(pieces: ["press delete\n"]), observer: FixedObserver(),
            executor: executor, log: log)
        _ = try? await run.run { _ in }
        let steps = log.load()
        let countdown = try #require(steps.first { $0.step == .countdown })
        let command = try #require(steps.first { $0.step == .command })
        #expect(countdown.verb == "press" && (countdown.took ?? 0) >= 300)
        #expect((command.took ?? .max) < countdown.took ?? 0)
    }

    @Test("A countdown stopped with Esc keeps its gate and countdown times, and the run's end")
    func stoppedCountdown() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = StepLog(url: folder.appendingPathComponent("steps.jsonl"))
        let gate = SafetyGate(decisions: Decisions(model: nil))
        let executor = GatedExecutor(DryRunExecutor(), gate: gate) { _ in false }
        let run = AgentRun(
            task: "delete it", planner: ScriptedPlanner(pieces: ["press delete\n"]), observer: FixedObserver(),
            executor: executor, log: log)
        await #expect(throws: AgentError.stopped) { try await run.run { _ in } }
        let steps = log.load().map(\.step)
        #expect(steps.suffix(3) == [.gate, .countdown, .ended] && !steps.contains(.command))
    }

    @Test("A live-do trace keeps each line and what came of it, owner-only")
    func trace() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("morse-do-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let trace = LiveTrace(url: folder.appendingPathComponent("trace.jsonl"))
        let run = AgentRun(
            task: "go", planner: ScriptedPlanner(pieces: ["click #2\nhello there\ndone\n"]),
            observer: FixedObserver(), executor: DryRunExecutor(), trace: trace)
        _ = try await run.run { _ in }
        let lines = trace.load()
        #expect(lines.map(\.step) == ["observe", "request", "first_text", "ran", "unreadable", "refused", "reply_end"])
        #expect(lines[0].app == "Safari" && lines[0].controls == 3)
        #expect(lines[3].line == "click #2" && lines[4].line == "hello there")
        let mode = try FileManager.default.attributesOfItem(atPath: trace.url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        trace.heard("go")
        trace.answered("It's noon.")
        trace.offered("Want me to do that?")
        #expect(trace.load().suffix(3).map(\.step) == ["heard", "answer", "offer"])
        #expect(trace.load().suffix(3).map(\.line) == ["go", "It's noon.", "Want me to do that?"])
    }
}
