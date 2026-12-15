import Foundation
import Synchronization
import Testing

@testable import MorseModels
@testable import MorsePipeline

/// Keep the pipeline and its child tasks on a concurrent queue while measuring their
/// deadlines. Full-project scans can otherwise occupy every cooperative worker for
/// seconds. DispatchQueue itself only conforms to TaskExecutor on macOS 15.4 and up.
final class TimerTestExecutor: TaskExecutor {
    private let queue = DispatchQueue(label: "morse.test.timer", attributes: .concurrent)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}

/// A cleanup model whose requests each follow a script: start writing after
/// `writes` (never, if nil), then finish with `result` after `ends`.
private final class Scripted: Cleanup, Sendable {
    struct Step: Sendable {
        var writes: Duration?
        var ends: Duration
        var result: Result<String, CleanupError>
    }

    let name = "Scripted"
    let allowsBackup: Bool
    private let steps: [Step]
    private let sent = Mutex(0)
    private let stopped = Mutex<[Int]>([])

    init(_ steps: [Step], allowsBackup: Bool = true) {
        self.steps = steps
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
                try await Task.sleep(for: writes)
                firstText()
                try await Task.sleep(for: step.ends - writes)
            } else {
                try await Task.sleep(for: step.ends)
            }
        } catch is CancellationError {
            stopped.withLock { $0.append(index) }
            throw CancellationError()
        }
        return try step.result.get()
    }
}

private func ms(_ n: Int) -> Duration { .milliseconds(n) }

/// Runs a race on its own threads, as `PipelineBackupTests` does: on a slow or busy Mac
/// (GitHub's 3-core runner, or the pre-push check beside other builds) the shared
/// cooperative threads can be held by other tests for seconds, which once let a 5 s
/// "stuck" request finish before a backup timed for 100 ms.
private func race<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
    try await withTaskExecutorPreference(TimerTestExecutor()) { try await work() }
}

@Suite struct CleanupBackupTests {
    @Test("A request that starts writing in time is the only one sent")
    func noBackupWhenFast() async throws {
        // Writes at 20 ms, backup at 500: a wide margin, so a busy Mac (the pre-push check
        // runs while other sessions build) can't push the first text past the backup.
        let model = Scripted([.init(writes: ms(20), ends: ms(600), result: .success("first"))])
        let (reply, run) = try await race { try await model.clean("said", backupAfter: ms(500)) }
        #expect(reply == "first")
        #expect(run.backup == .notSent)
        #expect(model.requests == 1)
        // No stopwatch check on firstText: "no backup sent" already proves it came in time,
        // and a loaded Mac can stretch the 20 ms sleep past any fixed bound.
        #expect(run.firstText != nil)
    }

    @Test("A request stuck before writing gets a backup, and the faster reply is used")
    func backupWins() async throws {
        let model = Scripted([
            .init(writes: nil, ends: .seconds(5), result: .success("first")),
            .init(writes: ms(20), ends: ms(60), result: .success("backup")),
        ])
        let (reply, run) = try await race { try await model.clean("said", backupAfter: ms(100)) }
        #expect(reply == "backup")
        #expect(run.backup == .won)
        #expect(model.requests == 2)
        // The stuck request was cancelled, not waited out for its 5 s. Asserted directly
        // rather than with a stopwatch, which a Mac busy with other builds can stretch.
        #expect(model.cancelled == [0])
        // Counted from the first request, as the user waited: backup delay + its own start.
        #expect(try #require(run.firstText) >= ms(120))
    }

    @Test("If the first request still finishes first, its reply is used")
    func firstStillWins() async throws {
        let model = Scripted([
            .init(writes: ms(150), ends: ms(200), result: .success("first")),
            .init(writes: ms(500), ends: ms(900), result: .success("backup")),
        ])
        let (reply, run) = try await race { try await model.clean("said", backupAfter: ms(100)) }
        #expect(reply == "first")
        #expect(run.backup == .lost)
    }

    @Test("A request that fails before the backup is due isn't sent again")
    func fastFailureIsReported() async {
        let model = Scripted([.init(writes: nil, ends: ms(10), result: .failure(.badKey))])
        await #expect(throws: CleanupError.badKey) {
            try await race { try await model.clean("said", backupAfter: ms(200)) }
        }
        try? await Task.sleep(for: ms(300))
        #expect(model.requests == 1)
    }

    @Test("If the first request fails after the backup went out, the backup's reply is used")
    func backupCoversFailure() async throws {
        let model = Scripted([
            .init(writes: nil, ends: ms(150), result: .failure(.server(500))),
            .init(writes: ms(100), ends: ms(150), result: .success("backup")),
        ])
        let (reply, run) = try await race { try await model.clean("said", backupAfter: ms(50)) }
        #expect(reply == "backup")
        #expect(run.backup == .won)
    }

    @Test("When both fail, the first request's reason is given, even if the backup failed sooner")
    func bothFail() async {
        let model = Scripted([
            .init(writes: nil, ends: ms(300), result: .failure(.busy)),
            .init(writes: nil, ends: ms(20), result: .failure(.server(503))),
        ])
        await #expect(throws: CleanupError.busy) {
            try await race { try await model.clean("said", backupAfter: ms(80)) }
        }
    }

    @Test("No backup delay: one request, however slow")
    func backupOff() async throws {
        let model = Scripted([.init(writes: ms(150), ends: ms(160), result: .success("only"))])
        let (reply, run) = try await race { try await model.clean("said", backupAfter: nil) }
        #expect(reply == "only")
        #expect(run.backup == .notSent)
        #expect(model.requests == 1)
    }
}

@Suite struct PipelineBackupTests {
    private let speech = FixedSpeech(text: "so um we should ship it")
    private let stuckThenFast = [
        Scripted.Step(writes: nil, ends: .seconds(5), result: .success("We should ship it.")),
        Scripted.Step(writes: .milliseconds(10), ends: .milliseconds(30), result: .success("We should ship it.")),
    ]

    private func runCleanup(_ pipeline: Pipeline) async throws -> Dictation {
        try await withTaskExecutorPreference(TimerTestExecutor()) {
            try await pipeline.run(testTone, context: Context(), mode: .clean)
        }
    }

    @Test("The pipeline sends a backup to a cloud model that's slow to start, and reports it")
    func pipelineBacksUp() async throws {
        let model = Scripted(stuckThenFast)
        let pipeline = Pipeline(
            speech: speech, cleanup: model, cleanupBackupAfter: .milliseconds(50))
        let result = try await runCleanup(pipeline)
        #expect(result.outcome == .paste("We should ship it."))
        guard case .cleaned(let took, let run) = result.cleanup else {
            Issue.record("not cleaned: \(String(describing: result.cleanup))"); return
        }
        #expect(run.backup == .won)
        // The stuck request was cancelled, not waited out for its 5 s.
        #expect(model.cancelled == [0])
        // Far below the 5 s it would take otherwise, and the 4 s limit, so load can't trip it.
        #expect(took < .seconds(3))
    }

    @Test("Never a backup to a model on this Mac: it waits for the one request")
    func noBackupLocally() async throws {
        let model = Scripted(
            [.init(writes: .milliseconds(200), ends: .milliseconds(250), result: .success("We should ship it."))],
            allowsBackup: false)
        let pipeline = Pipeline(
            speech: speech, cleanup: model, cleanupBackupAfter: .milliseconds(50))
        let result = try await runCleanup(pipeline)
        #expect(result.outcome == .paste("We should ship it."))
        #expect(model.requests == 1)
    }

    @Test("The 4-second limit still holds when both requests are stuck")
    func timeoutStillHolds() async throws {
        let model = Scripted([.init(writes: nil, ends: .seconds(10), result: .success("late"))])
        let pipeline = Pipeline(
            // A wide gap between the backup (20 ms) and the limit (1 s), so a Mac busy with
            // other builds still sends the backup before the limit ends the wait.
            speech: speech, cleanup: model, cleanupTimeout: .seconds(1),
            cleanupBackupAfter: .milliseconds(20))
        let result = try await runCleanup(pipeline)
        #expect(result.outcome == .paste("so um we should ship it"))
        #expect(result.cleanup == .failed(.timeout))
        #expect(model.requests == 2)
        #expect(result.cleanupBackupSent)
    }
}
