import Foundation
import Testing

@testable import CloudBench

/// A key that must never show up in anything the bench prints.
let secret = "sk-test-SECRET-0123456789"
/// One second of a tone, sent 40 times faster than real time.
let tone = (0..<16_000).map { Float(sin(Double($0) * 0.05)) * 0.3 }
let fast = Pacer(speed: 40)
let terms = ["MorseKit", "AppModel", "SpeechToText"]

func field(_ name: String, _ value: String) -> String {
    "name=\"\(name)\"\r\n\r\n\(value)\r\n"
}

func json(_ object: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: object) }

@Suite struct BatchTranscribers {
    @Test func openAISendsTheClipAsAWAVWithKeywords() async throws {
        let server = try await FakeServer { _ in .http(status: 200, body: [json(["text": "Open AppModel."])]) }
        var preset = OpenAICompatibleTranscriber.Preset.openAI
        preset.base = server.http
        let run = try await OpenAICompatibleTranscriber(preset: preset, key: secret, keyterms: terms).transcribe(tone)
        #expect(run.text == "Open AppModel.")
        let request = try #require(server.requests.first)
        #expect(request.method == "POST")
        #expect(request.path == "/v1/audio/transcriptions")
        #expect(request.headers["authorization"] == "Bearer \(secret)")
        #expect(request.headers["content-type"]?.hasPrefix("multipart/form-data; boundary=") == true)
        let body = request.bodyText
        #expect(body.contains(field("model", "gpt-transcribe")))
        #expect(body.contains(field("languages[]", "en")))
        for term in terms { #expect(body.contains(field("keywords[]", term))) }
        #expect(body.contains("filename=\"clip.wav\""))
        let wav = try #require(request.body.range(of: Data("RIFF".utf8)))
        let decoded = try #require(WAV.decode(request.body[wav.lowerBound...]))
        #expect(decoded.rate == 16_000)
        #expect(decoded.samples.count >= tone.count)
    }

    @Test func groqSendsOneLanguageAndNoKeywords() async throws {
        let server = try await FakeServer { _ in .http(status: 200, body: [json(["text": "hi"])]) }
        var preset = OpenAICompatibleTranscriber.Preset.groq
        preset.base = server.http.appending(path: "openai")
        _ = try await OpenAICompatibleTranscriber(preset: preset, key: secret, keyterms: terms).transcribe(tone)
        let request = try #require(server.requests.first)
        #expect(request.path == "/openai/v1/audio/transcriptions")
        #expect(request.bodyText.contains(field("model", "whisper-large-v3-turbo")))
        #expect(request.bodyText.contains(field("language", "en")))
        #expect(!request.bodyText.contains("keywords"))
    }

    @Test func anErrorNamesTheStatusButNeverTheKey() async throws {
        Redaction.register(secret)
        // A server that echoes the header back, as some error pages do.
        let server = try await FakeServer { request in
            .http(status: 401, body: [Data("{\"error\":\"bad key \(request.headers["authorization"] ?? "")\"}".utf8)])
        }
        var preset = OpenAICompatibleTranscriber.Preset.openAI
        preset.base = server.http
        let error = await #expect(throws: CloudFailure.self) {
            try await OpenAICompatibleTranscriber(preset: preset, key: secret).transcribe(tone)
        }
        let text = try #require(error).description
        #expect(text.contains("HTTP 401"))
        #expect(text.contains("check the key"))
        #expect(!text.contains(secret))
        #expect(text.contains("[key]"))
    }

    @Test func assemblyAIUploadsSubmitsPollsAndDeletes() async throws {
        let polls = Counter()
        let server = try await FakeServer { request in
            switch (request.method, request.path) {
            case ("POST", "/v2/upload"): return .http(status: 200, body: [json(["upload_url": "https://cdn/x"])])
            case ("POST", "/v2/transcript"): return .http(status: 200, body: [json(["id": "t1", "status": "queued"])])
            case ("GET", "/v2/transcript/t1"):
                let status = polls.next() < 2 ? "processing" : "completed"
                return .http(status: 200, body: [json(["id": "t1", "status": status, "text": "Open AppModel."])])
            default: return .http(status: 200, body: [json([:])])
            }
        }
        var batch = AssemblyAIBatch(key: secret, keyterms: terms, base: server.http)
        batch.poll = .milliseconds(5)
        let run = try await batch.transcribe(tone)
        #expect(run.text == "Open AppModel.")
        let requests = server.requests
        #expect(requests.allSatisfy { $0.headers["authorization"] == secret })
        #expect(WAV.decode(requests[0].body) != nil)
        let job = requests[1].json
        #expect(job["audio_url"] as? String == "https://cdn/x")
        #expect(job["speech_models"] as? [String] == ["assemblyai-stt-3-7"])
        #expect(job["keyterms_prompt"] as? [String] == terms)
        try await Task.sleep(for: .milliseconds(100))
        #expect(server.requests.contains { $0.method == "DELETE" && $0.path == "/v2/transcript/t1" })
    }

    @Test func assemblyAIBatchReportsAFailedJob() async throws {
        let server = try await FakeServer { request in
            request.path == "/v2/upload"
                ? .http(status: 200, body: [json(["upload_url": "u"])])
                : .http(status: 200, body: [json(["id": "t2", "status": "error", "error": "audio too short"])])
        }
        await #expect(throws: CloudFailure.self) {
            try await AssemblyAIBatch(key: secret, base: server.http).transcribe(tone)
        }
    }
}

@Suite struct ElevenLabsTranscribers {
    @Test func scribeBatchSendsRawPCMKeytermsAndAsksForNoLogging() async throws {
        let server = try await FakeServer { _ in .http(status: 200, body: [json(["text": "Open AppModel."])]) }
        let run = try await ScribeBatch(key: secret, keyterms: terms, base: server.http).transcribe(tone)
        #expect(run.text == "Open AppModel.")
        #expect(run.note == nil)
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/speech-to-text")
        #expect(request.values("enable_logging") == ["false"])
        #expect(request.headers["xi-api-key"] == secret)
        #expect(request.bodyText.contains(field("model_id", "scribe_v3")))
        #expect(request.bodyText.contains(field("file_format", "pcm_s16le_16")))
        for term in terms { #expect(request.bodyText.contains(field("keyterms", term))) }
        // Raw PCM, not a WAV: two bytes a sample.
        #expect(request.body.range(of: Data("RIFF".utf8)) == nil)
    }

    @Test func aRefusedNoLoggingFlagFallsBackOnceAndSaysSo() async throws {
        let server = try await FakeServer { request in
            request.values("enable_logging") == ["false"]
                ? .http(status: 403, body: [json(["detail": ["status": "zero_retention_not_allowed"]])])
                : .http(status: 200, body: [json(["text": "ok"])])
        }
        let scribe = ScribeBatch(key: secret, base: server.http)
        let first = try await scribe.transcribe(tone)
        #expect(first.text == "ok")
        #expect(first.note?.contains("ran with logging on") == true)
        let second = try await scribe.transcribe(tone)
        #expect(second.note?.contains("ran with logging on") == true)
        // Two calls for the first clip, one for the second.
        #expect(server.requests.count == 3)
        #expect(server.requests.last?.values("enable_logging") == [])
    }

    @Test func scribeLiveStreamsChunksAndCommitsTheLastOne() async throws {
        let server = try await FakeServer { _ in
            .socket { socket in
                try await socket.send(json: ["message_type": "session_started", "session_id": "s"])
                var partial = false
                while let message = try await socket.receiveJSON() {
                    if !partial {
                        partial = true
                        try await socket.send(json: ["message_type": "partial_transcript", "text": "open"])
                    }
                    if message["commit"] as? Bool == true {
                        try await socket.send(json: ["message_type": "committed_transcript", "text": "Open AppModel."])
                    }
                }
            }
        }
        let run = try await ScribeLive(key: secret, keyterms: terms, base: server.ws, pacer: fast).transcribe(tone)
        #expect(run.text == "Open AppModel.")
        #expect(run.firstMs != nil)
        #expect(run.connectMs != nil)
        let request = try #require(server.requests.first)
        #expect(request.path == "/v1/speech-to-text/realtime")
        #expect(request.headers["xi-api-key"] == secret)
        #expect(request.values("model_id") == ["scribe_v3_live"])
        #expect(request.values("audio_format") == ["pcm_16000"])
        #expect(request.values("commit_strategy") == ["manual"])
        #expect(request.values("keyterms") == terms)
        #expect(request.values("enable_logging") == ["false"])
    }

    @Test func scribeLiveChunksAreBase64PCMAndOnlyTheLastCommits() async throws {
        let frames = FrameLog()
        let server = try await FakeServer { _ in
            .socket { socket in
                while let message = try await socket.receiveJSON() {
                    frames.add(message)
                    if message["commit"] as? Bool == true {
                        try await socket.send(json: ["message_type": "committed_transcript", "text": "x"])
                    }
                }
            }
        }
        _ = try await ScribeLive(key: secret, base: server.ws, pacer: fast).transcribe(tone)
        let chunks = frames.all
        #expect(chunks.count == 10)
        #expect(chunks.allSatisfy { $0["message_type"] as? String == "input_audio_chunk" && $0["sample_rate"] as? Int == 16_000 })
        #expect(chunks.dropLast().allSatisfy { $0["commit"] as? Bool == false })
        let bytes = chunks.compactMap { ($0["audio_base_64"] as? String).flatMap { Data(base64Encoded: $0) }?.count }
        #expect(bytes.reduce(0, +) == tone.count * 2)
    }

    @Test func scribeLiveErrorsCarryTheirType() async throws {
        let server = try await FakeServer { request in
            .socket { socket in
                _ = try await socket.receiveJSON()
                try await socket.send(json: ["message_type": "quota_exceeded", "error": "out of credit"])
            }
        }
        var live = ScribeLive(key: secret, base: server.ws, pacer: fast)
        live.model = "scribe_v3_live"
        let error = await #expect(throws: CloudFailure.self) { try await live.transcribe(tone) }
        #expect(error?.description.contains("quota_exceeded") == true)
    }
}

final class Counter: Sendable {
    private let value = Mutex(0)
    func next() -> Int { value.withLock { defer { $0 += 1 }; return $0 } }
}

final class FrameLog: Sendable {
    private let frames = Mutex<[Data]>([])
    func add(_ frame: [String: Any]) {
        let data = json(frame)
        frames.withLock { $0.append(data) }
    }
    var all: [[String: Any]] {
        frames.withLock { $0 }.map { (try? JSONSerialization.jsonObject(with: $0) as? [String: Any]) ?? [:] }
    }
}

import Synchronization
