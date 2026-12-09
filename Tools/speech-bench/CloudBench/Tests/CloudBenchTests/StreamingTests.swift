import Foundation
import Testing

@testable import CloudBench

@Suite struct StreamingTranscribers {
    @Test func assemblyAIStreamsPCMThenForcesTheEndpoint() async throws {
        let server = try await FakeServer { _ in
            .socket { socket in
                try await socket.send(json: ["type": "Begin", "configuration": ["model": "assemblyai-stt-3-7-realtime-agent"]])
                var bytes = 0
                while let frame = try await socket.receive() {
                    switch frame {
                    case .binary(let data):
                        bytes += data.count
                        // A pause mid-clip: an early turn ends on its own.
                        if bytes == 16_000 {
                            try await socket.send(json: ["type": "Turn", "transcript": "Open", "end_of_turn": true])
                        }
                    case .text(let text) where text.contains("ForceEndpoint"):
                        try await socket.send(json: ["type": "Turn", "transcript": "AppModel.", "end_of_turn": false])
                        try await socket.send(json: ["type": "Turn", "transcript": "AppModel.", "end_of_turn": true])
                    case .text: continue
                    }
                }
            }
        }
        let run = try await AssemblyAIRealtime(key: secret, keyterms: terms, base: server.ws, pacer: fast).transcribe(tone)
        #expect(run.text == "Open AppModel.")
        #expect(run.note == nil)
        let request = try #require(server.requests.first)
        #expect(request.path == "/v3/ws")
        #expect(request.headers["authorization"] == secret)
        #expect(request.values("speech_model") == ["assemblyai-stt-3-7-realtime-agent"])
        #expect(request.values("encoding") == ["pcm_s16le"])
        #expect(request.values("sample_rate") == ["16000"])
        let keyterms = try #require(request.values("keyterms_prompt").first)
        #expect(try JSONSerialization.jsonObject(with: Data(keyterms.utf8)) as? [String] == terms)
    }

    @Test func assemblyAISendsFiftyMillisecondFramesAndTerminates() async throws {
        let socketBox = SocketBox()
        let server = try await FakeServer { _ in
            .socket { socket in
                socketBox.set(socket)
                while let frame = try await socket.receive() {
                    if case .text(let text) = frame, text.contains("ForceEndpoint") {
                        try await socket.send(json: ["type": "Turn", "transcript": "x", "end_of_turn": true])
                    }
                }
            }
        }
        _ = try await AssemblyAIRealtime(key: secret, base: server.ws, pacer: fast).transcribe(tone)
        try await Task.sleep(for: .milliseconds(50))
        let frames = try #require(socketBox.socket).received
        let audio = frames.compactMap { if case .binary(let data) = $0 { data.count } else { nil } }
        #expect(audio.count == 20)
        #expect(audio.allSatisfy { $0 == 1600 })
        let texts = frames.compactMap { if case .text(let text) = $0 { text } else { nil } }
        #expect(texts.contains { $0.contains("\"ForceEndpoint\"") })
        #expect(texts.contains { $0.contains("\"Terminate\"") })
    }

    @Test func assemblyAIErrorsAreReported() async throws {
        let server = try await FakeServer { _ in
            .socket { socket in
                _ = try await socket.receive()
                try await socket.send(json: ["type": "Error", "error_code": 1008, "error": "Insufficient funds"])
            }
        }
        let error = await #expect(throws: CloudFailure.self) {
            try await AssemblyAIRealtime(key: secret, base: server.ws, pacer: fast).transcribe(tone)
        }
        #expect(error?.description.contains("Insufficient funds") == true)
    }

    @Test func sonioxSendsItsConfigFirstAndStopsAtFin() async throws {
        let socketBox = SocketBox()
        let server = try await FakeServer { _ in
            .socket { socket in
                socketBox.set(socket)
                while let frame = try await socket.receive() {
                    guard case .text(let text) = frame else {
                        try await socket.send(json: ["tokens": [["text": "Open", "is_final": false]]])
                        continue
                    }
                    if text.contains("finalize") {
                        try await socket.send(json: [
                            "tokens": [
                                ["text": "Open", "is_final": true], ["text": " AppModel.", "is_final": true],
                                ["text": "<fin>", "is_final": true],
                            ]
                        ])
                    }
                    if text.isEmpty { try await socket.send(json: ["tokens": [], "finished": true]) }
                }
            }
        }
        let run = try await SonioxRealtime(key: secret, keyterms: terms, base: server.ws, pacer: fast).transcribe(tone)
        #expect(run.text == "Open AppModel.")
        #expect(run.firstMs != nil)
        let request = try #require(server.requests.first)
        #expect(request.path == "/transcribe-websocket")
        #expect(request.headers["authorization"] == "Bearer \(secret)")
        try await Task.sleep(for: .milliseconds(50))
        let frames = try #require(socketBox.socket).received
        guard case .text(let first) = frames.first else {
            Issue.record("the config wasn't the first message")
            return
        }
        let config = try #require(try JSONSerialization.jsonObject(with: Data(first.utf8)) as? [String: Any])
        #expect(config["model"] as? String == "stt-rt-v6")
        #expect(config["audio_format"] as? String == "pcm_s16le")
        #expect(config["sample_rate"] as? Int == 16_000)
        #expect((config["context"] as? [String: Any])?["terms"] as? [String] == terms)
        // The key goes in the header only, never in the config (refused from 2027-01-15).
        #expect(!first.contains(secret))
        #expect(frames.contains(.text("")))
    }

    @Test func sonioxErrorsAreReported() async throws {
        let server = try await FakeServer { _ in
            .socket { socket in
                _ = try await socket.receive()
                try await socket.send(json: ["error_code": 402, "error_message": "Balance exhausted"])
            }
        }
        let error = await #expect(throws: CloudFailure.self) {
            try await SonioxRealtime(key: secret, base: server.ws, pacer: fast).transcribe(tone)
        }
        #expect(error?.description.contains("Balance exhausted") == true)
    }

    @Test func deepgramFinalizesAndOptsOutOfTraining() async throws {
        let server = try await FakeServer { _ in
            .socket { socket in
                while let frame = try await socket.receive() {
                    if case .text(let text) = frame, text.contains("Finalize") {
                        try await socket.send(json: [
                            "type": "Results", "is_final": true, "from_finalize": true,
                            "channel": ["alternatives": [["transcript": "Open AppModel."]]],
                        ])
                    }
                }
            }
        }
        let run = try await Deepgram(key: secret, model: .nova3Keyterms, keyterms: terms, base: server.ws, pacer: fast)
            .transcribe(tone)
        #expect(run.text == "Open AppModel.")
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/listen")
        #expect(request.headers["authorization"] == "Token \(secret)")
        #expect(request.values("mip_opt_out") == ["true"])
        #expect(request.values("model") == ["nova-3"])
        #expect(request.values("keyterm") == terms)
    }

    @Test func aRefusedSocketSaysSoWithoutTheKey() async throws {
        Redaction.register(secret)
        let server = try await FakeServer { _ in .http(status: 401, body: [Data("no \(secret)".utf8)]) }
        let error = await #expect(throws: CloudFailure.self) {
            try await SonioxRealtime(key: secret, base: server.ws, pacer: fast).transcribe(tone)
        }
        let text = try #require(error).description
        #expect(text.contains("refused"))
        #expect(text.contains("401"))
        #expect(!text.contains(secret))
    }

    @Test func aSilentServerTimesOut() async throws {
        let server = try await FakeServer { _ in
            .socket { socket in
                while try await socket.receive() != nil {}
            }
        }
        var soniox = SonioxRealtime(key: secret, base: server.ws, pacer: fast)
        soniox.model = "stt-rt-v6"
        let started = ContinuousClock.now
        await #expect(throws: CloudFailure.self) { try await soniox.transcribe(tone) }
        #expect(started.duration(to: .now) < .seconds(10))
    }
}

final class SocketBox: Sendable {
    private let held = Mutex<FakeServer.Socket?>(nil)
    func set(_ socket: FakeServer.Socket) { held.withLock { $0 = socket } }
    var socket: FakeServer.Socket? { held.withLock { $0 } }
}

import Synchronization
