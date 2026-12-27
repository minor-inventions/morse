import Foundation
import Testing

@testable import CloudBench

@Suite struct RetentionTests {
    @Test(arguments: [200, 403, 429, 500])
    func unrelatedFailuresNeverEnableLogging(status: Int) async throws {
        let server = try await FakeServer { _ in
            let code = status == 403 ? "invalid_key" : "zero_retention_not_allowed"
            return .http(status: status, body: [json(["detail": ["status": code]])])
        }
        let batch = ScribeBatch(key: secret, base: server.http)
        let voice = ElevenLabsVoice(key: secret, base: server.http)
        for _ in 0..<2 {
            await #expect(throws: CloudFailure.self) { try await batch.transcribe(tone) }
            if status != 200 {
                await #expect(throws: CloudFailure.self) { try await voice.speak("test") }
            }
        }
        #expect(server.requests.count == (status == 200 ? 2 : 4))
        #expect(server.requests.allSatisfy { $0.values("enable_logging") == ["false"] })
    }

    @Test func socketErrorsDoNotResendAudioOrText() async throws {
        let server = try await FakeServer { _ in
            .socket { socket in
                _ = try await socket.receiveJSON()
                try await socket.send(json: ["message_type": "quota_exceeded", "error": "zero_retention_not_allowed"])
            }
        }
        await #expect(throws: CloudFailure.self) {
            try await ScribeLive(key: secret, base: server.ws, pacer: fast).transcribe(tone)
        }
        await #expect(throws: CloudFailure.self) {
            try await ElevenLabsDialogueVoice(key: secret, base: server.ws).speak("test")
        }
        #expect(server.requests.count == 2)
        #expect(server.requests.allSatisfy { $0.values("enable_logging") == ["false"] })
    }

    @Test func cancellationAndTimeoutDoNotRetry() async {
        let logging = Logging()
        let failures: [any Error] = [CancellationError(), URLError(.timedOut)]
        for failure in failures {
            var attempts = [Bool]()
            do {
                let _: Void = try await logging.fallback({ enabled in
                    attempts.append(enabled)
                    throw failure
                }, note: { _, _ in })
                Issue.record("Expected failure")
            } catch {
                #expect(type(of: error) == type(of: failure))
            }
            #expect(attempts == [false])
        }
    }
}
