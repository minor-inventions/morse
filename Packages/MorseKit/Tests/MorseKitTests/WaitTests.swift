import Foundation
import MorseCore
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

@Suite struct WaitTests {
    @Test("wait ends once the screen has changed from the picture and held still")
    func waitEndsWhenSettled() async {
        let clock = SkippingClock()
        // As the picture, repainting, the new page, the new page.
        let glances = Glances([glance(0), glance(90), glance(200), glance(200)])
        let early = await Settle.change(from: glance(0), clock: clock, cap: .milliseconds(5000)) { glances.next() }
        #expect(early)
        #expect(clock.elapsed.withLock { $0 } == .milliseconds(300))
    }

    @Test("wait on a screen that never changes, or can't be seen, leaves the cap to the pause")
    func waitWithoutChange() async {
        let clock = SkippingClock()
        let still = await Settle.change(from: glance(0), clock: clock, cap: .milliseconds(2000)) { glance(0) }
        #expect(!still)
        #expect(clock.elapsed.withLock { $0 } == .milliseconds(2000))
        let blind = SkippingClock()
        #expect(!(await Settle.change(from: glance(0), clock: blind, cap: .seconds(2)) { nil }))
        #expect(!(await Settle.change(from: nil, clock: blind, cap: .seconds(2)) { glance(0) }))
        #expect(blind.elapsed.withLock { $0 } == .zero)
    }

    @Test("A live wait ends when the screen settles, never before the settle steps before it need")
    func waitRacesThePause() async throws {
        final class Watching: Observer {
            let clock = ManualClock()
            func observe() async throws -> Sight { AgentFixtures.observation }
            func settle(after seen: Sight) async { try? await clock.sleep(for: .milliseconds(400)) }
            func changed(after seen: Sight, within cap: Duration) async -> Bool {
                (try? await clock.sleep(for: .milliseconds(200))) != nil
            }
        }
        struct Live: CommandExecutor {
            let clock: ManualClock
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
                if case .wait(let ms) = command { try await clock.sleep(for: .milliseconds(ms)) }
                return "ran"
            }
        }
        let observer = Watching()
        let replies = Mutex(["press cmd+l\nwait 5000\n", "done\n"])
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { output in
                output.yield(replies.withLock { $0.removeFirst() })
                output.finish()
            }
        }
        let events = Mutex<[String]>([])
        let run = AgentRun(
            task: "go", planner: planner, observer: observer, executor: Live(clock: observer.clock), turns: 2)
        let task = Task {
            try await run.run { event in
                if case .ran(.wait, _, let effect, _) = event { events.withLock { $0.append(effect) } }
            }
        }
        defer { task.cancel() }
        // The pause, the change and the earlier press's settle all wait on the clock.
        try await observer.clock.waitForTimers(3)
        observer.clock.advance(by: .milliseconds(200))
        // Changed and still, but the press's settle isn't done.
        #expect(planner.asked.withLock { $0.count } == 1)
        observer.clock.advance(by: .milliseconds(200))
        #expect(try await task.value == .done(nil))
        #expect(planner.asked.withLock { $0.count } == 2)
        #expect(events.withLock { $0.first?.contains("the screen changed and settled") } == true)
    }
}
