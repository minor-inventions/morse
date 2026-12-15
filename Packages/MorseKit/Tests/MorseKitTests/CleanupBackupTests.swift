import Foundation
import Synchronization
import Testing

@testable import MorseModels
@testable import MorsePipeline

/// A cleanup model whose requests each follow a script, timed on the test's clock: start
/// writing after `writes` (never, if nil), then finish with `result` after `ends`.
private final class Scripted: Cleanup, Sendable {
    struct Step: Sendable {
        var writes: Duration?
        var ends: Duration
        var result: Result<String, CleanupError>
    }

    let name = "Scripted"
    let allowsBackup: Bool
    let clock: ManualClock
    private let steps: [Step]
    private let sent = Mutex(0)
    private let stopped = Mutex<[Int]>([])

    init(_ steps: [Step], clock: ManualClock, allowsBackup: Bool = true) {
        self.steps = steps
        self.clock = clock
        self.allowsBackup = allowsBackup
    }

    /// How many requests went out.
    var requests: Int { sent.withLock { $0 } }

    /// Which requests (0 is the first) were cancelled before their script ran out.
    var cancelled: [Int] { stopped.withLock { $0.sorted() } }

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        let (index, step) = sent.withLock { count in
            defer { count += 1 }
            return (count, steps[min(count, steps.count - 1)])
        }
        do {
            if let writes = step.writes {
                try await clock.sleep(for: writes)
                firstText()
                try await clock.sleep(for: step.ends - writes)
            } else {
                try await clock.sleep(for: step.ends)
            }
        } catch is CancellationError {
            stopped.withLock { $0.append(index) }
            throw CancellationError()
        }
        return try step.result.get()
    }
}

private func ms(_ n: Int) -> Duration { .milliseconds(n) }

/// Each test moves the clock itself, waiting first for the timers it expects, so the race
/// plays out the same on any Mac, however slow or busy (ADR 0076).
@Suite struct CleanupBackupTests {
    let clock = ManualClock()

    private func race(_ model: Scripted, backupAfter: Duration?) -> Task<(String, CleanupRun), any Error> {
        let clock = clock
        return Task { try await model.clean("said", backupAfter: backupAfter, sleeper: clock) }
    }

    /// Waits for `timers` timers, then moves the clock on by `step`.
    private func step(_ timers: Int, _ step: Duration) async throws {
        try await clock.waitForTimers(timers)
        clock.advance(by: step)
    }

    @Test("A request that starts writing in time is the only one sent")
    func noBackupWhenFast() async throws {
        let model = Scripted([.init(writes: ms(20), ends: ms(600), result: .success("first"))], clock: clock)
        let running = race(model, backupAfter: ms(500))
        try await step(2, ms(20))  // the request and the backup timer; it writes at 20 ms
        try await step(2, ms(580))  // the backup timer fires at 500 and sends nothing
        let (reply, run) = try await running.value
        #expect(reply == "first")
        #expect(run.backup == .notSent)
        #expect(model.requests == 1)
        #expect(run.firstText == ms(20))
    }

    @Test("A request stuck before writing gets a backup, and the faster reply is used")
    func backupWins() async throws {
        let model = Scripted(
            [
                .init(writes: nil, ends: .seconds(5), result: .success("first")),
                .init(writes: ms(20), ends: ms(60), result: .success("backup")),
            ], clock: clock)
        let running = race(model, backupAfter: ms(100))
        try await step(2, ms(100))  // the stuck request and the backup timer: the backup goes out
        try await step(2, ms(20))  // the backup writes
        try await step(2, ms(40))  // and finishes, long before the stuck one's 5 s
        let (reply, run) = try await running.value
        #expect(reply == "backup")
        #expect(run.backup == .won)
        #expect(model.requests == 2)
        // The stuck request was cancelled, not waited out.
        #expect(model.cancelled == [0])
        // Counted from the first request, as the user waited: backup delay + its own start.
        #expect(run.firstText == ms(120))
    }

    @Test("If the first request still finishes first, its reply is used")
    func firstStillWins() async throws {
        let model = Scripted(
            [
                .init(writes: ms(150), ends: ms(200), result: .success("first")),
                .init(writes: ms(500), ends: ms(900), result: .success("backup")),
            ], clock: clock)
        let running = race(model, backupAfter: ms(100))
        try await step(2, ms(100))  // the backup goes out
        try await step(2, ms(50))  // the first request writes at 150
        try await step(2, ms(50))  // and finishes at 200
        let (reply, run) = try await running.value
        #expect(reply == "first")
        #expect(run.backup == .lost)
        #expect(model.cancelled == [1])
    }

    @Test("A request that fails before the backup is due isn't sent again")
    func fastFailureIsReported() async throws {
        let model = Scripted([.init(writes: nil, ends: ms(10), result: .failure(.badKey))], clock: clock)
        let running = race(model, backupAfter: ms(200))
        try await step(2, ms(10))
        await #expect(throws: CleanupError.badKey) { try await running.value }
        // Well past when the backup was due: still one request.
        clock.advance(by: ms(300))
        #expect(model.requests == 1)
        #expect(clock.waiting == 0)
    }

    @Test("If the first request fails after the backup went out, the backup's reply is used")
    func backupCoversFailure() async throws {
        let model = Scripted(
            [
                .init(writes: nil, ends: ms(150), result: .failure(.server(500))),
                .init(writes: ms(100), ends: ms(150), result: .success("backup")),
            ], clock: clock)
        let running = race(model, backupAfter: ms(50))
        try await step(2, ms(50))  // the backup goes out
        try await step(2, ms(100))  // at 150 the first fails and the backup writes
        try await step(1, ms(50))  // the backup finishes
        let (reply, run) = try await running.value
        #expect(reply == "backup")
        #expect(run.backup == .won)
    }

    @Test("When both fail, the first request's reason is given, even if the backup failed sooner")
    func bothFail() async throws {
        let model = Scripted(
            [
                .init(writes: nil, ends: ms(300), result: .failure(.busy)),
                .init(writes: nil, ends: ms(20), result: .failure(.server(503))),
            ], clock: clock)
        let running = race(model, backupAfter: ms(80))
        try await step(2, ms(80))  // the backup goes out
        try await step(2, ms(20))  // and fails at 100
        try await step(1, ms(200))  // the first fails at 300
        await #expect(throws: CleanupError.busy) { try await running.value }
    }

    @Test("No backup delay: one request, however slow")
    func backupOff() async throws {
        let model = Scripted([.init(writes: ms(150), ends: ms(160), result: .success("only"))], clock: clock)
        let running = race(model, backupAfter: nil)
        try await step(1, ms(150))
        try await step(1, ms(10))
        let (reply, run) = try await running.value
        #expect(reply == "only")
        #expect(run.backup == .notSent)
        #expect(model.requests == 1)
    }
}

@Suite struct PipelineBackupTests {
    private let speech = FixedSpeech(text: "so um we should ship it")
    let clock = ManualClock()
    private var stuckThenFast: [Scripted.Step] {
        [
            Scripted.Step(writes: nil, ends: .seconds(5), result: .success("We should ship it.")),
            Scripted.Step(writes: .milliseconds(10), ends: .milliseconds(30), result: .success("We should ship it.")),
        ]
    }

    private func start(_ pipeline: Pipeline) -> Task<Dictation, any Error> {
        Task { try await pipeline.run(testTone, context: Context(), mode: .clean) }
    }

    /// Waits for `timers` timers, then moves the clock on by `step`.
    private func step(_ timers: Int, _ step: Duration) async throws {
        try await clock.waitForTimers(timers)
        clock.advance(by: step)
    }

    @Test("The pipeline sends a backup to a cloud model that's slow to start, and reports it")
    func pipelineBacksUp() async throws {
        let model = Scripted(stuckThenFast, clock: clock)
        let pipeline = Pipeline(
            speech: speech, cleanup: model, cleanupBackupAfter: .milliseconds(50), sleeper: clock)
        let running = start(pipeline)
        try await step(3, .milliseconds(50))  // the limit, the stuck request, the backup timer
        try await step(3, .milliseconds(10))  // the backup writes
        try await step(3, .milliseconds(20))  // and finishes
        let result = try await running.value
        #expect(result.outcome == .paste("We should ship it."))
        guard case .cleaned(_, let run) = result.cleanup else {
            Issue.record("not cleaned: \(String(describing: result.cleanup))"); return
        }
        #expect(run.backup == .won)
        // The stuck request was cancelled, not waited out for its 5 s.
        #expect(model.cancelled == [0])
    }

    @Test("Never a backup to a model on this Mac: it waits for the one request")
    func noBackupLocally() async throws {
        let model = Scripted(
            [.init(writes: .milliseconds(200), ends: .milliseconds(250), result: .success("We should ship it."))],
            clock: clock, allowsBackup: false)
        let pipeline = Pipeline(
            speech: speech, cleanup: model, cleanupBackupAfter: .milliseconds(50), sleeper: clock)
        let running = start(pipeline)
        try await step(2, .milliseconds(200))  // the limit and the one request; no backup timer
        try await step(2, .milliseconds(50))
        let result = try await running.value
        #expect(result.outcome == .paste("We should ship it."))
        #expect(model.requests == 1)
    }

    @Test("The 4-second limit still holds when both requests are stuck")
    func timeoutStillHolds() async throws {
        let model = Scripted([.init(writes: nil, ends: .seconds(10), result: .success("late"))], clock: clock)
        let pipeline = Pipeline(
            speech: speech, cleanup: model, cleanupTimeout: .seconds(1),
            cleanupBackupAfter: .milliseconds(20), sleeper: clock)
        let running = start(pipeline)
        try await step(3, .milliseconds(20))  // the backup goes out
        try await step(3, .milliseconds(980))  // the limit ends the wait at 1 s
        let result = try await running.value
        #expect(result.outcome == .paste("so um we should ship it"))
        #expect(result.cleanup == .failed(.timeout))
        #expect(model.requests == 2)
        #expect(result.cleanupBackupSent)
    }
}
