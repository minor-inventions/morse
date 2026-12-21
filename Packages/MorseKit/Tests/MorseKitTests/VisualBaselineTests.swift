import MorseDo
import MorseShell
import Synchronization
import Testing

@Suite struct VisualBaselineTests {
    // Synthetic only. Both observations and provider responses are in memory.
    @Test func firstCommand() async throws {
        for shortcut in [false, true] {
            for deferred in [false, true] {
                var samples: [Duration] = []
                for _ in 0..<31 {
                    let observer = FixedObserver()
                    let source: any Observer = shortcut && !deferred ? LookAhead(observer) : observer
                    let planner = ScriptedPlanner(pieces: ["click 20 20\ndone \"Clicked\"\n"])
                    let first = Mutex<Duration?>(nil)
                    let start = ContinuousClock.now
                    if deferred {
                        let route = VisualRoute.choose(
                            "Click Save", context: .fresh, entry: shortcut ? .shortcut : .chat)
                        guard route == .act else { Issue.record("Wrong route"); return }
                    }
                    let run = AgentRun(
                        task: "Click Save", planner: planner, observer: source,
                        executor: WatchedExecutor { _ in
                            first.withLock { if $0 == nil { $0 = start.duration(to: .now) } }
                        })
                    _ = try await run.run { _ in }
                    samples.append(try #require(first.withLock { $0 }))
                }
                let warm = samples.dropFirst().sorted()
                print(
                    "Dry first command, deferred=\(deferred) shortcut=\(shortcut) first=\(samples[0]) median=\(warm[14]) p95=\(warm[28])"
                )
            }
        }
    }
}
