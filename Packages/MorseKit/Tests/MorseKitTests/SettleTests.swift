import Foundation
import MorseContext
import MorseCore
import Synchronization
import Testing

@testable import MorseDo

/// A clock whose sleeps pass at once, moving its time on.
private final class SkippingClock: Sleeper {
    let elapsed = Mutex(Duration.zero)
    private let start = ContinuousClock.now
    var now: ContinuousClock.Instant { start + elapsed.withLock { $0 } }
    func sleep(for duration: Duration) async throws { elapsed.withLock { $0 += duration } }
}

private func glance(_ level: UInt8) -> Glance { Glance(levels: [UInt8](repeating: level, count: 64 * 40)) }

/// Glances in order, the last one again once they run out; counts how many were taken.
private final class Glances: Sendable {
    let queue: Mutex<[Glance?]>
    let taken = Mutex(0)
    init(_ list: [Glance?]) { queue = Mutex(list) }
    func next() -> Glance? {
        taken.withLock { $0 += 1 }
        return queue.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? nil }
    }
}

@Suite struct SettleTests {
    @Test("A page that repaints late is waited for: changed, then still")
    func repaintsLate() async {
        let clock = SkippingClock()
        // As it was, as it was, repainting, the new page, the new page.
        let glances = Glances([glance(0), glance(0), glance(90), glance(200), glance(200)])
        await Settle.wait(from: glance(0), clock: clock) { glances.next() }
        #expect(glances.taken.withLock { $0 } == 5)
        #expect(clock.elapsed.withLock { $0 } == .milliseconds(400))
    }

    @Test("Steps that change nothing that shows wait only the quiet time")
    func nothingShows() async {
        let clock = SkippingClock()
        let glances = Glances([glance(0)])
        await Settle.wait(from: glance(0), clock: clock) { glances.next() }
        #expect(clock.elapsed.withLock { $0 } == Settle.quiet)
    }

    @Test("A screen that never stops changing is looked at after the longest wait")
    func neverStill() async {
        let clock = SkippingClock()
        let flicker = (0..<40).map { glance($0 % 2 == 0 ? 0 : 200) }
        let glances = Glances(flicker)
        await Settle.wait(from: glance(100), clock: clock) { glances.next() }
        #expect(clock.elapsed.withLock { $0 } == Settle.longest)
    }

    @Test("Slow glances don't stretch the longest wait by more than the one under way")
    func slowGlances() async {
        let clock = SkippingClock()
        let flicker = Glances((0..<40).map { glance($0 % 2 == 0 ? 0 : 200) })
        await Settle.wait(from: glance(100), clock: clock) {
            // Each glance takes 70 ms.
            clock.elapsed.withLock { $0 += .milliseconds(70) }
            return flicker.next()
        }
        #expect(clock.elapsed.withLock { $0 } == Settle.longest + .milliseconds(70))
    }

    @Test("A caret blinking is not a change")
    func speck() {
        var levels = [UInt8](repeating: 0, count: 64 * 40)
        levels[5] = 255
        #expect(!Glance(levels: levels).differs(from: glance(0)))
        #expect(glance(0).differs(from: glance(200)))
    }

    @Test("After steps ran live, the next look waits for the screen; after a dry run it doesn't")
    func onlyAfterLiveSteps() async throws {
        final class Watching: Observer {
            let settled = Mutex(0)
            func observe() async throws -> Sight { AgentFixtures.observation }
            func settle(after seen: Sight) async { settled.withLock { $0 += 1 } }
        }
        struct Live: CommandExecutor {
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "ran" }
        }
        let observer = Watching()
        let replies = Mutex(["press cmd+l\n", "press cmd+t\n", "done\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let run = AgentRun(task: "go", planner: planner, observer: observer, executor: Live(), turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        #expect(observer.settled.withLock { $0 } == 2)
        let dry = Watching()
        let again = AgentRun(
            task: "go", planner: ScriptedPlanner(pieces: ["press cmd+l\n"]), observer: dry, executor: DryRunExecutor(),
            turns: 2)
        _ = try await again.run { _ in }
        #expect(dry.settled.withLock { $0 } == 0)
    }
}
