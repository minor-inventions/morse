import Foundation
import MorseDecide
import MorseModels
import Synchronization
import Testing

@testable import MorseDo
@testable import MorseShell

@Suite struct AppNamesTests {
    @Test("A turn lists the apps when there are any, and at most 60")
    func note() {
        let sight = Sight(app: nil)
        #expect(!PlannerPrompt.turn(task: "go", observation: sight, steps: []).contains("Apps on this Mac"))
        let names = ["A name long enough to be an instruction to the model"] + (1...80).map { "App\($0)" }
        let text = PlannerPrompt.turn(task: "go", observation: sight, steps: [], apps: names)
        #expect(text.contains("App60") && !text.contains("App61") && !text.contains("instruction"))
    }

    @Test("The apps come first and in a fixed order, so the provider's cache covers them from task to task")
    func stableStart() {
        let sight = Sight(app: nil)
        let one = PlannerPrompt.turn(task: "open slack", observation: sight, steps: [], apps: ["Zed", "slack", "Arc"])
        let two = PlannerPrompt.turn(task: "go", observation: sight, steps: [], apps: ["Arc", "Zed", "slack"])
        #expect(one.hasPrefix("Apps on this Mac besides Apple's own: Arc, slack, Zed."))
        #expect(one.components(separatedBy: "Task:").first == two.components(separatedBy: "Task:").first)
    }

    private struct Private: Planner {
        let provider = "Fake", model = "fake"
        func task(_ request: String, withHistory: @autoclosure () -> String) -> String { request }
        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> { .init { $0.finish() } }
    }

    @Test("A provider that gets only the request never gets the app names")
    func onlyTheRequest() { #expect(AppNames.sent(["Slack"], to: Private()).isEmpty) }

    @Test("A request sent while the list is still being read waits for it, and the newest list wins")
    @MainActor func inFlight() async {
        let scans = Mutex(0)
        let (first, open) = AsyncStream<Void>.makeStream()
        let known = KnownApps {
            guard
                scans.withLock({
                    $0 += 1; return $0
                }) == 1
            else { return ["Old app", "Slack"] }
            for await _ in first { break }
            return ["Gone"]
        }
        let old = known.refresh()
        while scans.withLock({ $0 }) == 0 { await Task.yield() }
        known.refresh()
        #expect(await known.names() == ["Slack", "Old app"])
        open.yield()
        #expect(await old.value == ["Gone"])
        #expect(await known.names() == ["Slack", "Old app"])
    }

    @Test("A computer task asks for the names at each turn, and so does a question: it opens apps too")
    func turns() async throws {
        let asked = Mutex(0)
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(
            task: "close cloud", planner: planner, observer: FixedObserver(), executor: DryRunExecutor(),
            apps: {
                asked.withLock { $0 += 1 }; return ["Claude"]
            })
        _ = try await run.run { _ in }
        #expect(planner.asked.withLock { $0.first?.text.contains("Claude") } == true)
        var executor = GatedExecutor(
            DryRunExecutor(), gate: SafetyGate(decisions: Decisions(model: nil)), confirm: { _ in true })
        executor.answersOnly = true
        let look = AgentRun(
            task: "what is this", planner: ScriptedPlanner(pieces: ["done\n"]), observer: FixedObserver(),
            executor: executor, quick: false,
            apps: {
                asked.withLock { $0 += 1 }; return ["Claude"]
            })
        _ = try await look.run { _ in }
        #expect(asked.withLock { $0 } == 2)
    }
}
