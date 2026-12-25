import Foundation
import Testing

@testable import MorseDo
@testable import MorseModels

@Suite struct ClaudeCLICancellationTests {
    @Test("A child that starts draining a blocked input after cancellation gets no complete task")
    func blockedWrite() async throws {
        let scratch = TestFolder()
        let job = AgentJob()
        let file = try scratch.executable(
            "blocked",
            """
            #!/bin/sh
            set -eu
            exec 3<&0
            # Reads on after close() kills the shell, however slow the Mac is.
            (
                dd bs=1 count=1 of=/dev/null 2>/dev/null
                touch started
                while [ ! -f resume ] && [ -e blocked ]; do sleep 0.01; done
                if IFS= read -r line; then touch complete; fi
                touch ended
            ) <&3 &
            exec 3<&-
            wait
            """)
        // Far past any slow start, so only the cancellation can end the write.
        let limit = Duration.seconds(60)
        let writer = Task.detached {
            let child = Process()
            child.executableURL = file
            child.environment = ["PATH": "/usr/bin:/bin"]
            child.currentDirectoryURL = scratch.url
            let pipe = try AgentProcess(child, job: job, timeout: 60)
            defer { pipe.close() }
            try pipe.send(["type": "user", "text": String(repeating: "x", count: 1024 * 1024)])
        }
        try await Self.wait(for: "started", in: scratch, limit)
        job.cancel()
        try scratch.write("resume")
        await #expect(throws: CancellationError.self) { try await writer.value }
        try await Self.wait(for: "ended", in: scratch, limit)
        #expect(!FileManager.default.fileExists(atPath: scratch.url.appending(path: "complete").path))
    }

    private static func wait(for name: String, in scratch: TestFolder, _ limit: Duration) async throws {
        let deadline = ContinuousClock.now + limit
        while !FileManager.default.fileExists(atPath: scratch.url.appending(path: name).path) {
            try #require(ContinuousClock.now < deadline, "\(name) never appeared")
            try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped wait for the child's file
        }
    }

    private struct Failing: SessionPlanner, PlannerSession {
        let provider = "Fixture"
        let model = "synthetic"

        func openSession() -> any PlannerSession { self }

        func plan(_ turn: PlannerTurn) -> AsyncThrowingStream<String, any Error> {
            AsyncThrowingStream { $0.finish(throwing: AssistantError.refused) }
        }

        func close() async {
            #expect(RunReplies.current?.submit("late correction") == false)
        }
    }

    @Test("A failed request rejects late corrections before waiting for session cleanup")
    func lateCorrection() async throws {
        let run = AgentRun(task: "Synthetic", planner: Failing(), observer: FixedObserver(), executor: DryRunExecutor())
        await #expect(throws: AssistantError.refused) {
            try await RunReplies.$current.withValue(RunReplies()) { _ = try await run.run { _ in } }
        }
    }
}
