import Foundation
import Testing

@testable import CloudBench

let sentence = "Open the file on the left, and delete line forty two."
/// 0.1 s of 24 kHz PCM, in three pieces.
let pieces = (0..<3).map { _ in PCM.int16(tone.prefix(800)) }

@Suite struct Voices {
    @Test func fishStreamsPCMAndTimesTheFirstPiece() async throws {
        let server = try await FakeServer { _ in
            .http(status: 200, headers: ["Content-Type": "audio/pcm"], body: pieces, pause: .milliseconds(150))
        }
        let run = try await FishVoice(key: secret, base: server.http).speak(sentence)
        #expect(run.audio == pieces.reduce(Data(), +))
        #expect(run.format == .pcm16(rate: 24_000))
        // The first piece came before the server paused twice.
        #expect(run.totalMs - run.firstAudioMs >= 250)
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/tts")
        #expect(request.headers["authorization"] == "Bearer \(secret)")
        #expect(request.headers["model"] == "s3-pro")
        let body = request.json
        #expect(body["text"] as? String == sentence)
        #expect(body["format"] as? String == "pcm")
        #expect(body["sample_rate"] as? Int == 24_000)
        #expect(body["latency"] as? String == "low")
        #expect(body["reference_id"] as? String == FishVoice.defaultVoice)
    }

    @Test func theOpenAIShapeGoesToFishsCompatibleRoute() async throws {
        let server = try await FakeServer { _ in .http(status: 200, body: pieces) }
        var preset = OpenAISpeechVoice.Preset.fish
        preset.base = server.http.appending(path: "compat")
        _ = try await OpenAISpeechVoice(preset: preset, key: secret).speak(sentence)
        let request = try #require(server.requests.first)
        #expect(request.path == "/compat/v1/audio/speech")
        #expect(request.headers["authorization"] == "Bearer \(secret)")
        let body = request.json
        #expect(body["model"] as? String == "fish-audio/s3-pro")
        #expect(body["input"] as? String == sentence)
        #expect(body["voice"] as? String == FishVoice.defaultVoice)
        #expect(body["response_format"] as? String == "pcm16")
        #expect(body["sample_rate"] as? Int == 24_000)
    }

    @Test func anEmptyReplyIsAnError() async throws {
        let server = try await FakeServer { _ in .http(status: 200, body: [Data()]) }
        await #expect(throws: CloudFailure.self) { try await FishVoice(key: secret, base: server.http).speak(sentence) }
    }

    @Test func aVoiceErrorNeverShowsTheKey() async throws {
        Redaction.register(secret)
        let server = try await FakeServer { request in
            .http(status: 402, body: [Data("{\"message\":\"\(request.headers["authorization"] ?? "")\"}".utf8)])
        }
        let error = await #expect(throws: CloudFailure.self) {
            try await SpeechifyVoice(key: secret, base: server.http).speak(sentence)
        }
        let text = try #require(error).description
        #expect(text.contains("HTTP 402"))
        #expect(!text.contains(secret))
    }

    @Test func elevenLabsFlashAsksForPCMAndNoLogging() async throws {
        let server = try await FakeServer { _ in .http(status: 200, body: pieces) }
        let run = try await ElevenLabsVoice(key: secret, base: server.http).speak(sentence)
        #expect(run.note == nil)
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/text-to-speech/\(ElevenLabsVoice.defaultVoice)/stream")
        #expect(request.headers["xi-api-key"] == secret)
        #expect(request.values("output_format") == ["pcm_24000"])
        #expect(request.values("enable_logging") == ["false"])
        #expect(request.json["model_id"] as? String == "eleven_flash_v2_5")
    }

    @Test func elevenLabsV4TurboTalksOverTheDialogueSocket() async throws {
        let socketBox = SocketBox()
        let audio = pieces[0]
        let server = try await FakeServer { _ in
            .socket { socket in
                socketBox.set(socket)
                while let message = try await socket.receiveJSON() {
                    if message["flush"] as? Bool == true {
                        try await socket.send(json: ["audio": audio.base64EncodedString()])
                        try await socket.send(json: ["audio": audio.base64EncodedString(), "is_final": true])
                    }
                }
            }
        }
        let run = try await ElevenLabsDialogueVoice(key: secret, base: server.ws).speak(sentence)
        #expect(run.audio == audio + audio)
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/text-to-dialogue/stream-input")
        #expect(request.values("model_id") == ["eleven_v4_turbo"])
        #expect(request.values("output_format") == ["pcm_24000"])
        #expect(request.headers["xi-api-key"] == secret)
        try await Task.sleep(for: .milliseconds(50))
        let texts = try #require(socketBox.socket).received.compactMap { if case .text(let text) = $0 { text } else { nil } }
        #expect(texts[0].contains(ElevenLabsVoice.defaultVoice) && texts[0].contains("voices"))
        #expect(texts[1].contains("inputs") && texts[1].contains("delete line forty two"))
        #expect(texts[2].contains("flush"))
    }

    @Test func inworldReadsBase64PCMFromEachLine() async throws {
        let lines = pieces.map {
            json(["result": ["audioContent": $0.base64EncodedString()]]) + Data("\n".utf8)
        }
        let server = try await FakeServer { _ in .http(status: 200, body: lines, pause: .milliseconds(20)) }
        let run = try await InworldVoice(key: secret, model: "inworld-tts-2-flash", base: server.http).speak(sentence)
        #expect(run.audio == pieces.reduce(Data(), +))
        let request = try #require(server.requests.first)
        #expect(request.path == "/tts/v1/voice:stream")
        // The portal key is already base64: sent as given.
        #expect(request.headers["authorization"] == "Basic \(secret)")
        let body = request.json
        #expect(body["modelId"] as? String == "inworld-tts-2-flash")
        #expect(body["voiceId"] as? String == "Ashley")
        let config = try #require(body["audioConfig"] as? [String: Any])
        #expect(config["audioEncoding"] as? String == "PCM")
        #expect(config["sampleRateHertz"] as? Int == 24_000)
    }

    @Test func inworldErrorsInsideAnOKStreamAreCaught() async throws {
        let server = try await FakeServer { _ in
            .http(status: 200, body: [json(["error": ["code": 3, "message": "voice not found"]]) + Data("\n".utf8)])
        }
        let error = await #expect(throws: CloudFailure.self) {
            try await InworldVoice(key: secret, base: server.http).speak(sentence)
        }
        #expect(error?.description.contains("voice not found") == true)
    }

    @Test func cartesiaReadsChunkEventsUntilDone() async throws {
        let events = pieces.map { Data("data: \(String(decoding: json(["type": "chunk", "data": $0.base64EncodedString()]), as: UTF8.self))\n\n".utf8) }
            + [Data("data: {\"type\":\"done\",\"done\":true}\n\n".utf8)]
        let server = try await FakeServer { _ in
            .http(status: 200, headers: ["Content-Type": "text/event-stream"], body: events, pause: .milliseconds(20))
        }
        let run = try await CartesiaVoice(key: secret, base: server.http).speak(sentence)
        #expect(run.audio == pieces.reduce(Data(), +))
        let request = try #require(server.requests.first)
        #expect(request.path == "/tts/sse")
        #expect(request.headers["authorization"] == "Bearer \(secret)")
        #expect(request.headers["cartesia-version"] == "2026-08-14")
        let body = request.json
        #expect(body["model_id"] as? String == "sonic-3.6")
        #expect(body["transcript"] as? String == sentence)
        let format = try #require(body["output_format"] as? [String: Any])
        #expect(format["container"] as? String == "raw")
        #expect(format["encoding"] as? String == "pcm_s16le")
        #expect(format["sample_rate"] as? Int == 24_000)
    }

    @Test func speechifyNamesSimba35AndRawPCM() async throws {
        let server = try await FakeServer { _ in .http(status: 200, headers: ["Content-Type": "audio/L16"], body: pieces) }
        _ = try await SpeechifyVoice(key: secret, base: server.http).speak(sentence)
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/audio/stream")
        #expect(request.headers["authorization"] == "Bearer \(secret)")
        let body = request.json
        #expect(body["model"] as? String == "simba-3.5")
        #expect(body["output_format"] as? String == "pcm_24000")
        #expect(body["input"] as? String == sentence)
    }
}
