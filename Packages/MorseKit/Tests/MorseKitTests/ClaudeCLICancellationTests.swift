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
            (
                # close() sends TERM to the whole process group. Let the reader drain to EOF.
                trap '' TERM
                dd bs=1 count=1 of=frame 2>/dev/null
                test -s frame
                touch started
                while [ ! -f resume ]; do
                    # A killed test runner cannot remove its scratch folder.
                    [ -e blocked ] && kill -0 \(getpid()) || exit 1
                    sleep 0.01
                done
                cat >> frame
                mv frame received
            ) <&3 &
            exec 3<&-
            wait
            """)
        let limit: TimeInterval = 60
        // The send polls until it is cancelled. On a thread of its own it can't hold up the other tests.
        let writer = Task {
            try await withCheckedThrowingContinuation { (sent: CheckedContinuation<Void, any Error>) in
                Thread {
                    sent.resume(
                        with: Result {
                            let child = Process()
                            child.executableURL = file
                            child.environment = ["PATH": "/usr/bin:/bin"]
                            child.currentDirectoryURL = scratch.url
                            // Give the test its full startup budget before the send can time out.
                            let pipe = try AgentProcess(child, job: job, timeout: 2 * limit)
                            defer { pipe.close() }
                            try pipe.send(["type": "user", "text": String(repeating: "x", count: 1024 * 1024)])
                        })
                }.start()
            }
        }
        defer { job.cancel() }
        try await Self.wait(for: "started", in: scratch, .seconds(limit))
        job.cancel()
        try scratch.write("resume")
        await #expect(throws: CancellationError.self) { try await writer.value }
        try await Self.wait(for: "received", in: scratch, .seconds(limit))
        let received = try Data(contentsOf: scratch.url.appending(path: "received"))
        #expect(!received.contains(0x0A), "The child received a complete newline-delimited task")
    }

    private static func wait(for name: String, in scratch: TestFolder, _ limit: Duration) async throws {
        let deadline = ContinuousClock.now + limit
        while !FileManager.default.fileExists(atPath: scratch.url.appending(path: name).path) {
            try #require(ContinuousClock.now < deadline, "\(name) never appeared")
            try await Task.sleep(for: .milliseconds(10))  // timing-ok: capped wait for the child's file
        }
    }

    @Test("Even with space in the pipe, a cancelled job cannot write the task terminator")
    func cancelledTerminator() throws {
        let job = AgentJob()
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        var newline: UInt8 = 0x0A
        job.cancel()
        #expect(throws: CancellationError.self) {
            try job.writeIfActive(writer.fileDescriptor, &newline, 1)
        }
        try writer.close()
        #expect(try pipe.fileHandleForReading.readToEnd() == nil)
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
