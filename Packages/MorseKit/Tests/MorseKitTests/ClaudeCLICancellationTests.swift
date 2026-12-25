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
            dd bs=1 count=1 of=/dev/null 2>/dev/null
            touch started
            while [ ! -f resume ]; do :; done
            if IFS= read -r line; then touch complete; fi
            touch ended
            """)
        let writer = Task.detached {
            let child = Process()
            child.executableURL = file
            child.environment = ["PATH": "/usr/bin:/bin"]
            child.currentDirectoryURL = scratch.url
            let pipe = try AgentProcess(child, job: job, timeout: 5)
            defer { pipe.close() }
            try pipe.send(["type": "user", "text": String(repeating: "x", count: 1024 * 1024)])
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while !FileManager.default.fileExists(atPath: scratch.url.appending(path: "started").path) {
            try #require(ContinuousClock.now < deadline)
            await Task.yield()
        }
        try await Task.sleep(for: .seconds(5.2)) // PROBE
        job.cancel()
        try scratch.write("resume")
        await #expect(throws: CancellationError.self) { try await writer.value }
        #expect(FileManager.default.fileExists(atPath: scratch.url.appending(path: "ended").path))
        #expect(!FileManager.default.fileExists(atPath: scratch.url.appending(path: "complete").path))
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
