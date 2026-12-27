import Foundation
import Synchronization

/// What one cloud transcription returns. Times in milliseconds.
public struct HeardRun: Sendable {
    public var text: String
    /// End of audio (the key coming up) → the final text. For batch providers the upload
    /// starts then, so this is the whole request.
    public var finalMs: Double
    /// Streaming: opening the socket (TCP, TLS, upgrade). In an app this happens while the
    /// user talks, so it isn't part of release → text.
    public var connectMs: Double?
    /// Streaming: start of the clip → the first words back.
    public var firstMs: Double?
    /// Anything worth knowing about the run (a privacy flag the server refused, say).
    public var note: String?

    public init(text: String, finalMs: Double, connectMs: Double? = nil, firstMs: Double? = nil, note: String? = nil) {
        self.text = text
        self.finalMs = finalMs
        self.connectMs = connectMs
        self.firstMs = firstMs
        self.note = note
    }
}

/// A cloud speech-to-text provider, given 16 kHz mono samples.
public protocol Transcriber: Sendable {
    func transcribe(_ samples: [Float]) async throws -> HeardRun
}

/// Key terms cut to what a provider takes: at most `count` terms, each at most `length`
/// characters, `total` characters in all.
func trimmed(_ terms: [String], count: Int, length: Int = 50, total: Int = .max) -> [String] {
    var kept: [String] = []
    var used = 0
    for term in terms where term.count <= length && !term.isEmpty {
        guard kept.count < count, used + term.count <= total else { break }
        kept.append(term)
        used += term.count
    }
    return kept
}

// MARK: - OpenAI-compatible batch

/// `POST {base}/v1/audio/transcriptions`, multipart, the shape OpenAI, Groq and local servers
/// share. The whole clip goes up as a 16 kHz WAV when the key comes up.
public struct OpenAICompatibleTranscriber: Transcriber {
    public struct Preset: Sendable {
        public var name: String
        public var base: URL
        public var model: String
        /// gpt-transcribe takes `keywords[]` (literal terms) and `languages[]`; Whisper hosts
        /// take one `language` and a short `prompt`.
        public var keywords: Bool
        public var languages: Bool

        public static let openAI = Preset(
            name: "OpenAI", base: URL(string: "https://api.openai.com")!, model: "gpt-transcribe", keywords: true,
            languages: true)
        public static let groq = Preset(
            name: "Groq", base: URL(string: "https://api.groq.com/openai")!, model: "whisper-large-v3-turbo",
            keywords: false, languages: false)
    }

    public let preset: Preset
    public let key: String
    public let keyterms: [String]

    public init(preset: Preset, key: String, keyterms: [String] = []) {
        self.preset = preset
        self.key = key
        self.keyterms = keyterms
    }

    func request(_ samples: [Float]) -> URLRequest {
        var form = Multipart()
        form.field("model", preset.model)
        if preset.languages { form.field("languages[]", "en") } else { form.field("language", "en") }
        form.field("response_format", "json")
        if preset.keywords {
            for term in trimmed(keyterms, count: 100) { form.field("keywords[]", term) }
        }
        form.file("file", filename: "clip.wav", type: "audio/wav", data: WAV.encode(samples, rate: 16_000))
        return form.request(
            preset.base.appending(path: "v1/audio/transcriptions"), headers: ["Authorization": "Bearer \(key)"])
    }

    public func transcribe(_ samples: [Float]) async throws -> HeardRun {
        let request = request(samples)
        let started = ContinuousClock.now
        let (data, response) = try await Net.shared.send(request)
        let done = ContinuousClock.now
        guard (200..<300).contains(response.statusCode) else {
            throw CloudFailure(provider: preset.name, status: response.statusCode, body: data)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = json["text"] as? String
        else { throw CloudFailure("\(preset.name): no text in the reply") }
        return HeardRun(text: text, finalMs: started.ms(to: done))
    }
}

// MARK: - ElevenLabs Scribe

/// ElevenLabs' `enable_logging=false` (Zero Retention Mode) is for enterprise accounts only,
/// and its docs don't say what others get. Only an explicit refusal permits a retry
/// with logging on. A failed socket handshake alone gives us no provider code.
/// Once refused, later calls through the same adapter skip straight to logging on.
final class Logging: Sendable {
    private let refusal = Mutex<String?>(nil)

    func fallback<T>(
        _ run: (_ logging: Bool) async throws -> T, note: (inout T, String) -> Void
    ) async throws -> T {
        try Task.checkCancellation()
        if let reason = refusal.withLock({ $0 }) {
            var value = try await run(true)
            note(&value, reason)
            return value
        }
        do {
            return try await run(false)
        } catch let error as CloudFailure where error.refusedZeroRetention {
            try Task.checkCancellation()
            var value = try await run(true)
            try Task.checkCancellation()
            let reason = "ran with logging on: enable_logging=false failed (\(error))"
            refusal.withLock { $0 = reason }
            note(&value, reason)
            return value
        }
    }
}

/// Scribe v3, batch: the clip as raw 16 kHz PCM (`file_format=pcm_s16le_16`, which
/// ElevenLabs says is faster than a file it has to decode).
public struct ScribeBatch: Transcriber {
    let logging = Logging()
    public static let address = URL(string: "https://api.elevenlabs.io")!
    public let key: String
    public let keyterms: [String]
    public var base: URL
    public var model = "scribe_v3"

    public init(key: String, keyterms: [String] = [], base: URL = ScribeBatch.address) {
        self.key = key
        self.keyterms = keyterms
        self.base = base
    }

    func request(_ samples: [Float], logging: Bool) -> URLRequest {
        var form = Multipart()
        form.field("model_id", model)
        form.field("language_code", "en")
        form.field("file_format", "pcm_s16le_16")
        form.field("tag_audio_events", "false")
        form.field("timestamps_granularity", "none")
        for term in trimmed(keyterms, count: 1000) { form.field("keyterms", term) }
        form.file("file", filename: "clip.pcm", type: "application/octet-stream", data: PCM.int16(samples[...]))
        var url = URLComponents(url: base.appending(path: "v1/speech-to-text"), resolvingAgainstBaseURL: false)!
        if !logging { url.queryItems = [URLQueryItem(name: "enable_logging", value: "false")] }
        return form.request(url.url!, headers: ["xi-api-key": key])
    }

    public func transcribe(_ samples: [Float]) async throws -> HeardRun {
        try await logging.fallback({ try await run(samples, logging: $0) }, note: { $0.note = $1 })
    }

    private func run(_ samples: [Float], logging: Bool) async throws -> HeardRun {
        let request = request(samples, logging: logging)
        let started = ContinuousClock.now
        let (data, response) = try await Net.shared.send(request)
        let done = ContinuousClock.now
        guard (200..<300).contains(response.statusCode) else {
            throw CloudFailure(provider: "ElevenLabs Scribe", status: response.statusCode, body: data)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = json["text"] as? String
        else { throw CloudFailure("ElevenLabs Scribe: no text in the reply") }
        return HeardRun(text: text, finalMs: started.ms(to: done))
    }
}

/// Scribe v3 Live over its socket: 100 ms chunks (its docs ask for 0.1–1 s) at real-time
/// speed, base64 in JSON, the last one marked `commit: true`, which is what a key release
/// would send. The final text is the `committed_transcript` that follows.
public struct ScribeLive: Transcriber {
    let logging = Logging()
    public static let address = URL(string: "wss://api.elevenlabs.io")!
    public let key: String
    public let keyterms: [String]
    public var base: URL
    public var pacer: Pacer
    public var model = "scribe_v3_live"
    static let wait = Duration.seconds(6)

    public init(key: String, keyterms: [String] = [], base: URL = ScribeLive.address, pacer: Pacer = Pacer()) {
        self.key = key
        self.keyterms = keyterms
        self.base = base
        self.pacer = pacer
    }

    func request(logging: Bool) -> URLRequest {
        var url = URLComponents(url: base.appending(path: "v1/speech-to-text/realtime"), resolvingAgainstBaseURL: false)!
        url.queryItems =
            [
                URLQueryItem(name: "model_id", value: model),
                URLQueryItem(name: "audio_format", value: "pcm_16000"),
                URLQueryItem(name: "commit_strategy", value: "manual"),
                URLQueryItem(name: "language_code", value: "en"),
            ] + trimmed(keyterms, count: 100, total: 1000).map { URLQueryItem(name: "keyterms", value: $0) }
            + (logging ? [] : [URLQueryItem(name: "enable_logging", value: "false")])
        var request = URLRequest(url: url.url!)
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        return request
    }

    public func transcribe(_ samples: [Float]) async throws -> HeardRun {
        try await logging.fallback({ try await run(samples, logging: $0) }, note: { $0.note = $1 })
    }

    private func run(_ samples: [Float], logging: Bool) async throws -> HeardRun {
        let started = ContinuousClock.now
        let socket = try await Net.shared.openSocket(request(logging: logging), provider: "ElevenLabs Scribe Live")
        defer { socket.cancel(with: .normalClosure, reason: nil) }
        let connect = started.ms(to: .now)
        let clipStart = ContinuousClock.now
        let chunk = 1600
        let last = (samples.count - 1) / chunk * chunk
        let sender = Task {
            try await pacer.stream(samples, chunk: chunk) { piece in
                try await socket.sendJSON([
                    "message_type": "input_audio_chunk", "audio_base_64": PCM.int16(piece).base64EncodedString(),
                    "commit": piece.startIndex == last, "sample_rate": 16_000,
                ])
            }
        }
        defer { sender.cancel() }
        var first: ContinuousClock.Instant?
        let deadline = ContinuousClock.now + .seconds(Double(samples.count) / 16_000 / pacer.speed) + Self.wait
        while true {
            let reply = try await socket.receiveJSON(until: deadline)
            let type = reply["message_type"] as? String ?? ""
            let text = reply["text"] as? String ?? ""
            switch type {
            case "session_started": continue
            case "partial_transcript":
                if first == nil, !text.isEmpty { first = .now }
            case "committed_transcript", "committed_transcript_with_timestamps":
                let at = ContinuousClock.now
                let end = try await sender.value
                return HeardRun(
                    text: text, finalMs: end.ms(to: at), connectMs: connect, firstMs: first.map { clipStart.ms(to: $0) })
            default:
                let code = reply["code"] as? String ?? type
                if code == CloudFailure.retentionRefusal || reply["error"] != nil
                    || type.contains("error") || type.contains("exceeded")
                {
                    throw CloudFailure("ElevenLabs Scribe Live: \(type): \(reply["error"] ?? "")", providerCode: code)
                }
            }
        }
    }
}
