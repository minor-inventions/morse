import Foundation
import Synchronization

// AssemblyAI and Soniox: streaming sockets fed like a microphone, ended the way a key
// release would end them, and AssemblyAI's batch API.

// MARK: - AssemblyAI

/// STT-3.7 Realtime (the Agent model, which AssemblyAI tunes for a fast final): 50 ms binary
/// frames at real time, `ForceEndpoint` at release. The final text is the `Turn` with
/// `end_of_turn` that follows; earlier finished turns (a pause mid-clip) are kept in front.
/// Billed while the socket is open, so it closes as soon as the text is in.
public struct AssemblyAIRealtime: Transcriber {
    public static let address = URL(string: "wss://streaming.assemblyai.com")!
    public let key: String
    public let keyterms: [String]
    public var base: URL
    public var pacer: Pacer
    public var model = "assemblyai-stt-3-7-realtime-agent"
    static let wait = Duration.seconds(4)

    public init(key: String, keyterms: [String] = [], base: URL = AssemblyAIRealtime.address, pacer: Pacer = Pacer()) {
        self.key = key
        self.keyterms = keyterms
        self.base = base
        self.pacer = pacer
    }

    func request() -> URLRequest {
        var url = URLComponents(url: base.appending(path: "v3/ws"), resolvingAgainstBaseURL: false)!
        var query = [
            URLQueryItem(name: "speech_model", value: model),
            URLQueryItem(name: "encoding", value: "pcm_s16le"),
            URLQueryItem(name: "sample_rate", value: "16000"),
        ]
        let terms = trimmed(keyterms, count: 100)
        if !terms.isEmpty, let json = try? JSONSerialization.data(withJSONObject: terms) {
            query.append(URLQueryItem(name: "keyterms_prompt", value: String(decoding: json, as: UTF8.self)))
        }
        url.queryItems = query
        var request = URLRequest(url: url.url!)
        request.setValue(key, forHTTPHeaderField: "Authorization")
        return request
    }

    public func transcribe(_ samples: [Float]) async throws -> HeardRun {
        let started = ContinuousClock.now
        let socket = try await Net.shared.openSocket(request(), provider: "AssemblyAI")
        defer { socket.cancel(with: .normalClosure, reason: nil) }
        let connect = started.ms(to: .now)
        let clipStart = ContinuousClock.now
        let ended = Mutex<ContinuousClock.Instant?>(nil)
        let sender = Task {
            let end = try await pacer.stream(samples, chunk: 800) { try await socket.send(.data(PCM.int16($0))) }
            ended.withLock { $0 = end }
            try await socket.sendJSON(["type": "ForceEndpoint"])
            return end
        }
        defer { sender.cancel() }
        var done: [String] = []
        var first: ContinuousClock.Instant?
        var lastTurn: ContinuousClock.Instant?
        var model: String?
        let deadline = ContinuousClock.now + .seconds(Double(samples.count) / 16_000 / pacer.speed) + Self.wait
        while true {
            let reply: [String: Any]
            do {
                reply = try await socket.receiveJSON(until: deadline)
            } catch {
                // No turn after the forced endpoint: the last one that ended stands, late.
                guard let lastTurn, let end = try? await sender.value else { throw error }
                return HeardRun(
                    text: done.joined(separator: " "), finalMs: end.ms(to: lastTurn), connectMs: connect,
                    firstMs: first.map { clipStart.ms(to: $0) }, note: "no Turn after ForceEndpoint")
            }
            switch reply["type"] as? String {
            case "Begin":
                model = (reply["configuration"] as? [String: Any])?["model"] as? String
            case "Turn":
                let text = reply["transcript"] as? String ?? ""
                if first == nil, !text.isEmpty { first = .now }
                guard reply["end_of_turn"] as? Bool == true else { continue }
                let at = ContinuousClock.now
                if !text.isEmpty { done.append(text) }
                lastTurn = at
                // A turn that ended before the key came up is a pause mid-clip; keep listening.
                guard let end = ended.withLock({ $0 }) else { continue }
                try? await socket.sendJSON(["type": "Terminate"])
                let note = model.map { $0 == self.model ? nil : "server ran \($0)" } ?? nil
                return HeardRun(
                    text: done.joined(separator: " "), finalMs: end.ms(to: at), connectMs: connect,
                    firstMs: first.map { clipStart.ms(to: $0) }, note: note)
            case "Error":
                throw CloudFailure("AssemblyAI: \(reply["error_code"] ?? "") \(reply["error"] ?? "")")
            default: continue
            }
        }
    }
}

/// STT-3.7 batch: upload, submit, poll every 100 ms, then delete the transcript and its
/// upload straight away (AssemblyAI keeps them otherwise).
public struct AssemblyAIBatch: Transcriber {
    public static let address = URL(string: "https://api.assemblyai.com")!
    public let key: String
    public let keyterms: [String]
    public var base: URL
    public var poll = Duration.milliseconds(100)

    public init(key: String, keyterms: [String] = [], base: URL = AssemblyAIBatch.address) {
        self.key = key
        self.keyterms = keyterms
        self.base = base
    }

    private func call(_ method: String, _ path: String, body: Data? = nil, json: Bool = true) async throws -> [String: Any] {
        var request = URLRequest(url: base.appending(path: path))
        request.httpMethod = method
        request.setValue(key, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue(json ? "application/json" : "application/octet-stream", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Net.shared.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw CloudFailure(provider: "AssemblyAI", status: response.statusCode, body: data)
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    public func transcribe(_ samples: [Float]) async throws -> HeardRun {
        let started = ContinuousClock.now
        let upload = try await call("POST", "v2/upload", body: WAV.encode(samples, rate: 16_000), json: false)
        guard let audio = upload["upload_url"] as? String else { throw CloudFailure("AssemblyAI: no upload_url") }
        var job: [String: Any] = ["audio_url": audio, "speech_models": ["assemblyai-stt-3-7"], "language_code": "en"]
        let terms = trimmed(keyterms, count: 1000)
        if !terms.isEmpty { job["keyterms_prompt"] = terms }
        let submitted = try await call("POST", "v2/transcript", body: try JSONSerialization.data(withJSONObject: job))
        guard let id = submitted["id"] as? String else { throw CloudFailure("AssemblyAI: no transcript id") }
        let result: Result<HeardRun, any Error>
        do {
            result = .success(try await waitForTranscript(id, started: started))
        } catch {
            result = .failure(error)
        }

        // A cancelled poll must still clean up. Wait for the independent task so the
        // command cannot exit before the provider replies.
        let deletion = await Task {
            _ = try await call("DELETE", "v2/transcript/\(id)")
        }.result
        if case .failure(let error) = deletion {
            let warning = Redaction.scrub("AssemblyAI transcript deletion failed: \(error)")
            switch result {
            case .success(var run):
                run.note = warning
                return run
            case .failure(let primary):
                throw CloudFailure("\(primary) (\(warning))")
            }
        }
        return try result.get()
    }

    private func waitForTranscript(_ id: String, started: ContinuousClock.Instant) async throws -> HeardRun {
        while true {
            let state = try await call("GET", "v2/transcript/\(id)")
            switch state["status"] as? String {
            case "completed":
                return HeardRun(text: state["text"] as? String ?? "", finalMs: started.ms(to: .now))
            case "error":
                throw CloudFailure("AssemblyAI: \(state["error"] ?? "transcription failed")")
            default:
                guard started.duration(to: .now) < .seconds(60) else { throw CloudFailure("AssemblyAI: still queued after 60 s") }
                try await Task.sleep(for: poll)
            }
        }
    }
}

// MARK: - Soniox

/// Soniox v6 real-time: the config as the first message, 50 ms binary frames, `finalize`
/// at release, then an empty text frame to end the stream. Final tokens are kept as they
/// come; the `<fin>` token says finalizing is done.
public struct SonioxRealtime: Transcriber {
    public static let address = URL(string: "wss://stt-rt.soniox.com")!
    public let key: String
    public let keyterms: [String]
    public var base: URL
    public var pacer: Pacer
    public var model = "stt-rt-v6"
    static let wait = Duration.seconds(4)

    public init(key: String, keyterms: [String] = [], base: URL = SonioxRealtime.address, pacer: Pacer = Pacer()) {
        self.key = key
        self.keyterms = keyterms
        self.base = base
        self.pacer = pacer
    }

    func request() -> URLRequest {
        var request = URLRequest(url: base.appending(path: "transcribe-websocket"))
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    func config() -> [String: Any] {
        var config: [String: Any] = [
            "model": model, "audio_format": "pcm_s16le", "sample_rate": 16_000, "num_channels": 1,
            "language_hints": ["en"],
        ]
        let terms = trimmed(keyterms, count: 500)
        if !terms.isEmpty { config["context"] = ["terms": terms] }
        return config
    }

    public func transcribe(_ samples: [Float]) async throws -> HeardRun {
        let started = ContinuousClock.now
        let socket = try await Net.shared.openSocket(request(), provider: "Soniox")
        defer { socket.cancel(with: .normalClosure, reason: nil) }
        let connect = started.ms(to: .now)
        try await socket.sendJSON(config())
        let clipStart = ContinuousClock.now
        let sender = Task {
            let end = try await pacer.stream(samples, chunk: 800) { try await socket.send(.data(PCM.int16($0))) }
            try await socket.sendJSON(["type": "finalize"])
            return end
        }
        defer { sender.cancel() }
        var text = ""
        var first: ContinuousClock.Instant?
        let deadline = ContinuousClock.now + .seconds(Double(samples.count) / 16_000 / pacer.speed) + Self.wait
        while true {
            let reply = try await socket.receiveJSON(until: deadline)
            if let code = reply["error_code"] {
                throw CloudFailure("Soniox: \(code) \(reply["error_message"] ?? "")")
            }
            var finished = reply["finished"] as? Bool == true
            for token in reply["tokens"] as? [[String: Any]] ?? [] {
                let piece = token["text"] as? String ?? ""
                if first == nil, !piece.isEmpty, !piece.hasPrefix("<") { first = .now }
                guard token["is_final"] as? Bool == true else { continue }
                if piece == "<fin>" { finished = true } else if piece != "<end>" { text += piece }
            }
            guard finished else { continue }
            let at = ContinuousClock.now
            let end = try await sender.value
            try? await socket.send(.string(""))
            return HeardRun(
                text: text.trimmingCharacters(in: .whitespaces), finalMs: end.ms(to: at), connectMs: connect,
                firstMs: first.map { clipStart.ms(to: $0) })
        }
    }
}
