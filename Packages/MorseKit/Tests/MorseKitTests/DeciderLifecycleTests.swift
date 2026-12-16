import Foundation
import Synchronization
import Testing

@testable import MorseModels
@testable import MorseSpeech

/// Weights that load at once and answer when `open`, counting loads, releases and passes.
final class FakeWeights: Sendable {
    struct Counts {
        var loads = 0, releases = 0, passes = 0, running = 0, mostAtOnce = 0, failLoads = 0
        var open = true
    }

    let counts = Mutex(Counts())

    var closed: Bool {
        get { !counts.withLock { $0.open } }
        set { counts.withLock { $0.open = !newValue } }
    }

    func weights(idle: Duration = .milliseconds(30)) -> DownloadedDecider.Weights {
        .init(idle: idle, release: { self.counts.withLock { $0.releases += 1 } }) {
            try self.counts.withLock {
                $0.loads += 1
                if $0.failLoads > 0 {
                    $0.failLoads -= 1
                    throw LocalDecisionError.unavailable
                }
            }
            return Passes(owner: self)
        }
    }

    func decider(idle: Duration = .milliseconds(30)) -> DownloadedDecider {
        DownloadedDecider(folder: URL(filePath: "/nonexistent"), weights: weights(idle: idle))
    }

    struct Passes: DecisionPasses {
        let owner: FakeWeights

        func probabilities(_ request: LocalDecisionRequest) throws -> [[Double]] {
            owner.counts.withLock {
                $0.passes += 1
                $0.running += 1
                $0.mostAtOnce = max($0.mostAtOnce, $0.running)
            }
            // timing-ok: waits for the test to open it; no check reads how long.
            while owner.closed { Thread.sleep(forTimeInterval: 0.002) }
            // timing-ok: only widens the window where overlapping passes would show.
            Thread.sleep(forTimeInterval: 0.005)
            owner.counts.withLock { $0.running -= 1 }
            return request.questions.map { _ in [0.25, 0.75] }
        }
    }
}

let lifecycleRequest = LocalDecisionRequest(
    state: "", questions: [.init(instructions: "", options: ["No", "Yes"])])

/// Waits up to two seconds for `condition`.
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<400 {
        if condition() { return true }
        // timing-ok: polls; fails only after two seconds without the condition.
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

struct DeciderLifecycleTests {
    @Test("Past its deadline the caller returns at once, and the weights stay until the pass ends")
    func deadline() async throws {
        let fake = FakeWeights()
        fake.closed = true
        defer { fake.closed = false }
        let decider = fake.decider()
        let caller = Task { try await decider.probabilities(lifecycleRequest) }
        #expect(await eventually { fake.counts.withLock { $0.running } == 1 })

        // The caller is back while its pass is still held open.
        caller.cancel()
        await #expect(throws: CancellationError.self) { try await caller.value }
        #expect(fake.counts.withLock { $0.running } == 1)

        // Well past the idle time, the pass still runs, so nothing is released.
        // timing-ok: the pass is held open, so a slow clock only checks less, never fails.
        try await Task.sleep(for: .milliseconds(150))
        #expect(fake.counts.withLock { $0.releases } == 0)
        fake.closed = false
        #expect(await eventually { fake.counts.withLock { $0.releases } == 1 })
    }

    @Test("Passes run one at a time, and each caller gets its own rows")
    func oneAtATime() async throws {
        let fake = FakeWeights()
        let decider = fake.decider(idle: .seconds(60))
        try await withThrowingTaskGroup(of: [[Double]].self) { group in
            for _ in 0..<4 { group.addTask { try await decider.probabilities(lifecycleRequest) } }
            for try await rows in group { #expect(rows == [[0.25, 0.75]]) }
        }
        let counts = fake.counts.withLock { $0 }
        #expect(counts.passes == 4 && counts.mostAtOnce == 1 && counts.loads == 1)
    }

    @Test("A cancelled caller's queued pass never runs")
    func queuedCancelled() async throws {
        let fake = FakeWeights()
        fake.closed = true
        defer { fake.closed = false }
        let decider = fake.decider(idle: .seconds(60))
        let first = Task { try await decider.probabilities(lifecycleRequest) }
        #expect(await eventually { fake.counts.withLock { $0.running } == 1 })
        let second = Task { try await decider.probabilities(lifecycleRequest) }
        // timing-ok: if the second call is slower, it's cancelled earlier, and still never runs.
        try await Task.sleep(for: .milliseconds(50))
        second.cancel()
        await #expect(throws: CancellationError.self) { try await second.value }
        fake.closed = false
        #expect(try await first.value == [[0.25, 0.75]])
        // timing-ok: a slow clock could only miss a stray pass, never fail a right one.
        try await Task.sleep(for: .milliseconds(50))
        #expect(fake.counts.withLock { $0.passes } == 1)
    }

    @Test("A failed load lets the next request load again")
    func failedLoad() async throws {
        let fake = FakeWeights()
        fake.counts.withLock { $0.failLoads = 1 }
        let decider = fake.decider(idle: .seconds(60))
        await #expect(throws: LocalDecisionError.unavailable) { try await decider.probabilities(lifecycleRequest) }
        #expect(try await decider.probabilities(lifecycleRequest) == [[0.25, 0.75]])
        #expect(fake.counts.withLock { $0.loads } == 2)
    }

    @Test("Unused weights are released after the idle time and load again when asked")
    func idle() async throws {
        let fake = FakeWeights()
        let decider = fake.decider()
        _ = try await decider.probabilities(lifecycleRequest)
        #expect(await eventually { fake.counts.withLock { $0.releases } == 1 })
        _ = try await decider.probabilities(lifecycleRequest)
        #expect(fake.counts.withLock { $0.loads } == 2)
    }
}
