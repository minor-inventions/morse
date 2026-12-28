import Foundation
import Testing

@testable import CloudBench

@Suite struct AssemblyCleanupTests {
    private func server(status: String, onPoll: @escaping @Sendable () -> Void = {}) async throws -> FakeServer {
        try await FakeServer { request in
            switch (request.method, request.path) {
            case ("POST", "/v2/upload"): return .http(status: 200, body: [json(["upload_url": "u"])])
            case ("POST", "/v2/transcript"): return .http(status: 200, body: [json(["id": "job"])])
            case ("GET", "/v2/transcript/job"):
                onPoll()
                return .http(status: 200, body: [json(["status": status, "text": "ok", "error": "bad clip"])])
            case ("DELETE", "/v2/transcript/job"):
                if status == "processing" { return .http(status: 204, body: [Data()]) }
                return .http(status: 503, body: [Data("try ".utf8), Data("later".utf8)], pause: .milliseconds(100))
            default: return .http(status: 404, body: [Data()])
            }
        }
    }

    @Test func waitsForDeletionOutsideLatencyMeasurement() async throws {
        let fake = try await server(status: "completed")
        let start = ContinuousClock.now
        let run = try await AssemblyAIBatch(key: secret, base: fake.http).transcribe(tone)
        #expect(start.ms(to: .now) - run.finalMs >= 90)
        #expect(run.text == "ok")
        #expect(run.note?.contains("deletion failed") == true)
        #expect(run.note?.contains("try later") == true)
        #expect(fake.requests.filter { $0.method == "DELETE" }.count == 1)
    }

    @Test func reportsBothFailures() async throws {
        let fake = try await server(status: "error")
        let error = await #expect(throws: CloudFailure.self) {
            try await AssemblyAIBatch(key: secret, base: fake.http).transcribe(tone)
        }
        #expect(error?.description.contains("bad clip") == true)
        #expect(error?.description.contains("deletion failed") == true)
        #expect(error?.description.contains("try later") == true)
    }

    @Test func cancellationStillDeletesOnce() async throws {
        let (polls, signal) = AsyncStream<Void>.makeStream()
        let fake = try await server(status: "processing") { signal.finish() }
        let task = Task {
            defer { signal.finish() }
            return try await AssemblyAIBatch(key: secret, base: fake.http).transcribe(tone)
        }
        for await _ in polls {}
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Expected cancelled poll")
        } catch {
            #expect(error is CancellationError || (error as? URLError)?.code == .cancelled)
        }
        #expect(fake.requests.filter { $0.method == "DELETE" }.count == 1)
    }
}
