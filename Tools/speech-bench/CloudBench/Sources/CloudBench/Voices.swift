import Foundation

/// What one sentence from a cloud voice returns. Times in milliseconds from the moment the
/// request went out, as Morse's speaker would see them: one request per sentence.
public struct SpokenRun: Sendable {
    /// The audio as it came (raw PCM, or a file), for decoding and the blind listen.
    public var audio: Data
    public var format: AudioFormat
    /// Request → the first audio, the moment a speaker could start playing.
    public var firstAudioMs: Double
    /// Request → the last byte.
    public var totalMs: Double
    public var note: String?
}

/// A cloud voice: one sentence in, its audio out.
public protocol Voice: Sendable {
    func speak(_ sentence: String) async throws -> SpokenRun
}

/// Every voice is asked for 24 kHz 16-bit mono where it offers it, the rate Morse's speaker
/// plays at, so no voice is timed on a bigger or smaller stream than another.
public let voiceRate = 24_000

/// A voice whose reply is the audio bytes, streamed as they're made (Fish, the OpenAI shape,
/// ElevenLabs Flash, Speechify).
struct ByteStreamVoice {
    let provider: String
    let request: URLRequest
    let format: AudioFormat

    func speak() async throws -> SpokenRun {
        let started = ContinuousClock.now
        let (data, first) = try await Net.shared.streamBytes(request, provider: provider)
        let done = ContinuousClock.now
        guard data.count > 1, let first else { throw CloudFailure("\(provider): no audio in the reply") }
        return SpokenRun(audio: data, format: format, firstAudioMs: started.ms(to: first), totalMs: started.ms(to: done))
    }
}

// MARK: - Fish Audio (the baseline) and the OpenAI shape

/// Fish's own `/v1/tts`, exactly as Morse's Fish voice calls it: S3 Pro, raw PCM,
/// `latency: low`.
public struct FishVoice: Voice {
    public static let address = URL(string: "https://api.fish.audio")!
    /// The public English voice Morse's Fish voice uses by default.
    public static let defaultVoice = "9a9cf47702da476aa4629e2506d4a857"
    public let key: String
    public var voice: String
    public var base: URL

    public init(key: String, voice: String = FishVoice.defaultVoice, base: URL = FishVoice.address) {
        self.key = key
        self.voice = voice
        self.base = base
    }

    func request(_ sentence: String) throws -> URLRequest {
        try .json(
            base.appending(path: "v1/tts"), headers: ["Authorization": "Bearer \(key)", "model": "s3-pro"],
            body: [
                "text": sentence, "reference_id": voice, "format": "pcm", "sample_rate": voiceRate, "latency": "low",
                "normalize": true,
            ])
    }

    public func speak(_ sentence: String) async throws -> SpokenRun {
        try await ByteStreamVoice(provider: "Fish Audio", request: request(sentence), format: .pcm16(rate: voiceRate)).speak()
    }
}

/// OpenAI's `/v1/audio/speech` shape, which several providers and local servers copy. Presets
/// are data: a base URL, a model, a voice, and how each spells raw 16-bit PCM.
public struct OpenAISpeechVoice: Voice {
    public struct Preset: Sendable {
        public var name: String
        public var base: URL
        public var model: String
        public var voice: String
        /// `response_format` for 16-bit PCM, and any extra body fields.
        public var pcm: String
        public var extra: [String: Int]

        /// Fish's compatible route. Its `pcm` means 44.1 kHz; `pcm16` with `sample_rate` doesn't.
        public static let fish = Preset(
            name: "Fish (OpenAI route)", base: URL(string: "https://api.fish.audio/compat")!, model: "fish-audio/s3-pro",
            voice: FishVoice.defaultVoice, pcm: "pcm16", extra: ["sample_rate": voiceRate])
    }

    public let preset: Preset
    public let key: String

    public init(preset: Preset, key: String) {
        self.preset = preset
        self.key = key
    }

    func request(_ sentence: String) throws -> URLRequest {
        var body: [String: Any] = [
            "model": preset.model, "input": sentence, "voice": preset.voice, "response_format": preset.pcm,
        ]
        for (name, value) in preset.extra { body[name] = value }
        return try .json(
            preset.base.appending(path: "v1/audio/speech"), headers: ["Authorization": "Bearer \(key)"], body: body)
    }

    public func speak(_ sentence: String) async throws -> SpokenRun {
        try await ByteStreamVoice(provider: preset.name, request: request(sentence), format: .pcm16(rate: voiceRate)).speak()
    }
}

// MARK: - ElevenLabs

/// Flash v2.5 over the streaming HTTP endpoint, with `enable_logging=false` (retried with
/// logging on if the account can't have Zero Retention, as `ScribeBatch` does).
public struct ElevenLabsVoice: Voice {
    let logging = Logging()
    public static let address = URL(string: "https://api.elevenlabs.io")!
    /// "Eldrin", the Infinity voice ElevenLabs maps George to when the Default voices
    /// expire on 2026-12-31.
    public static let defaultVoice = "6WwXjDDEMyNmFG95zycZ"
    public let key: String
    public var voice: String
    public var model = "eleven_flash_v2_5"
    public var base: URL

    public init(key: String, voice: String = ElevenLabsVoice.defaultVoice, base: URL = ElevenLabsVoice.address) {
        self.key = key
        self.voice = voice
        self.base = base
    }

    func request(_ sentence: String, logging: Bool) throws -> URLRequest {
        var url = URLComponents(
            url: base.appending(path: "v1/text-to-speech/\(voice)/stream"), resolvingAgainstBaseURL: false)!
        url.queryItems =
            [URLQueryItem(name: "output_format", value: "pcm_\(voiceRate)")]
            + (logging ? [] : [URLQueryItem(name: "enable_logging", value: "false")])
        return try .json(url.url!, headers: ["xi-api-key": key], body: ["text": sentence, "model_id": model])
    }

    public func speak(_ sentence: String) async throws -> SpokenRun {
        try await logging.fallback(
            {
                try await ByteStreamVoice(
                    provider: "ElevenLabs", request: request(sentence, logging: $0), format: .pcm16(rate: voiceRate)
                ).speak()
            }, note: { $0.note = $1 })
    }
}

/// Eleven v4 Turbo, which ElevenLabs serves only on its Text-to-Dialogue socket: one voice,
/// the sentence, a flush. The socket opens per sentence, inside the timing, as an HTTP
/// request would.
public struct ElevenLabsDialogueVoice: Voice {
    let logging = Logging()
    public static let address = URL(string: "wss://api.elevenlabs.io")!
    public let key: String
    public var voice: String
    public var model = "eleven_v4_turbo"
    public var base: URL

    public init(key: String, voice: String = ElevenLabsVoice.defaultVoice, base: URL = ElevenLabsDialogueVoice.address) {
        self.key = key
        self.voice = voice
        self.base = base
    }

    func request(logging: Bool) -> URLRequest {
        var url = URLComponents(url: base.appending(path: "v1/text-to-dialogue/stream-input"), resolvingAgainstBaseURL: false)!
        url.queryItems =
            [
                URLQueryItem(name: "model_id", value: model), URLQueryItem(name: "output_format", value: "pcm_\(voiceRate)"),
            ] + (logging ? [] : [URLQueryItem(name: "enable_logging", value: "false")])
        var request = URLRequest(url: url.url!)
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        return request
    }

    public func speak(_ sentence: String) async throws -> SpokenRun {
        try await logging.fallback({ try await run(sentence, logging: $0) }, note: { $0.note = $1 })
    }

    private func run(_ sentence: String, logging: Bool) async throws -> SpokenRun {
        let started = ContinuousClock.now
        let socket = try await Net.shared.openSocket(request(logging: logging), provider: "ElevenLabs v4 Turbo")
        defer { socket.cancel(with: .normalClosure, reason: nil) }
        try await socket.sendJSON(["voices": [voice]])
        try await socket.sendJSON(["inputs": [["text": sentence, "voice_id": voice]]])
        try await socket.sendJSON(["flush": true])
        var audio = Data()
        var first: ContinuousClock.Instant?
        let deadline = started + .seconds(20)
        while true {
            let reply = try await socket.receiveJSON(until: deadline)
            if let error = reply["error"] ?? reply["message"], reply["audio"] == nil {
                throw CloudFailure(
                    "ElevenLabs v4 Turbo: \(error) \(reply["code"] ?? "")", providerCode: reply["code"] as? String)
            }
            if let base64 = reply["audio"] as? String, let piece = Data(base64Encoded: base64), !piece.isEmpty {
                if first == nil { first = .now }
                audio.append(piece)
            }
            if reply["is_final"] as? Bool == true || reply["is_final_audio_for_turn"] as? Bool == true { break }
        }
        let done = ContinuousClock.now
        try? await socket.sendJSON(["close_socket": true])
        guard let first, !audio.isEmpty else { throw CloudFailure("ElevenLabs v4 Turbo: no audio") }
        return SpokenRun(
            audio: audio, format: .pcm16(rate: voiceRate), firstAudioMs: started.ms(to: first), totalMs: started.ms(to: done))
    }
}

// MARK: - Inworld, Cartesia, Speechify

/// Inworld TTS-2 (or TTS-2 Flash) on `voice:stream`: NDJSON lines, each with base64 PCM in
/// `result.audioContent`. An error can arrive as a line inside a 200.
public struct InworldVoice: Voice {
    public static let address = URL(string: "https://api.inworld.ai")!
    public let key: String
    public var model: String
    public var voice = "Ashley"
    public var base: URL

    public init(key: String, model: String = "inworld-tts-2", base: URL = InworldVoice.address) {
        self.key = key
        self.model = model
        self.base = base
    }

    func request(_ sentence: String) throws -> URLRequest {
        // Inworld's portal key is already base64 of "id:secret"; its docs say to send it as is.
        try .json(
            base.appending(path: "tts/v1/voice:stream"), headers: ["Authorization": "Basic \(key)"],
            body: [
                "text": sentence, "voiceId": voice, "modelId": model,
                "audioConfig": ["audioEncoding": "PCM", "sampleRateHertz": voiceRate],
            ])
    }

    public func speak(_ sentence: String) async throws -> SpokenRun {
        let request = try request(sentence)
        let started = ContinuousClock.now
        var audio = Data()
        var first: ContinuousClock.Instant?
        try await Net.shared.streamLines(request, provider: "Inworld") { line in
            guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return true }
            if let error = json["error"] as? [String: Any] {
                throw CloudFailure("Inworld: \(error["code"] ?? "") \(error["message"] ?? "")")
            }
            if let base64 = (json["result"] as? [String: Any])?["audioContent"] as? String,
                let piece = Data(base64Encoded: base64), !piece.isEmpty
            {
                if first == nil { first = .now }
                audio.append(piece)
            }
            return true
        }
        let done = ContinuousClock.now
        guard let first, !audio.isEmpty else { throw CloudFailure("Inworld: no audio") }
        return SpokenRun(
            audio: audio, format: .pcm16(rate: voiceRate), firstAudioMs: started.ms(to: first), totalMs: started.ms(to: done))
    }
}

/// Cartesia Sonic 3.6 over server-sent events: `chunk` events with base64 PCM, then `done`.
public struct CartesiaVoice: Voice {
    public static let address = URL(string: "https://api.cartesia.ai")!
    /// "Skylar", the voice in Cartesia's API reference examples.
    public static let defaultVoice = "db6b0ed5-d5d3-463d-ae85-518a07d3c2b4"
    public static let version = "2026-08-14"
    public let key: String
    public var voice = CartesiaVoice.defaultVoice
    public var model = "sonic-3.6"
    public var base: URL

    public init(key: String, base: URL = CartesiaVoice.address) {
        self.key = key
        self.base = base
    }

    func request(_ sentence: String) throws -> URLRequest {
        try .json(
            base.appending(path: "tts/sse"),
            headers: ["Authorization": "Bearer \(key)", "Cartesia-Version": Self.version],
            body: [
                "model_id": model, "transcript": sentence, "voice": ["mode": "id", "id": voice], "language": "en",
                "output_format": ["container": "raw", "encoding": "pcm_s16le", "sample_rate": voiceRate],
            ])
    }

    public func speak(_ sentence: String) async throws -> SpokenRun {
        let request = try request(sentence)
        let started = ContinuousClock.now
        var audio = Data()
        var first: ContinuousClock.Instant?
        try await Net.shared.streamLines(request, provider: "Cartesia") { line in
            guard line.hasPrefix("data:"),
                let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any]
            else { return true }
            switch json["type"] as? String {
            case "chunk":
                if let base64 = json["data"] as? String, let piece = Data(base64Encoded: base64), !piece.isEmpty {
                    if first == nil { first = .now }
                    audio.append(piece)
                }
                return true
            case "done": return false
            case "error":
                throw CloudFailure("Cartesia: \(json["status_code"] ?? "") \(json["title"] ?? "") \(json["message"] ?? "")")
            default: return json["done"] as? Bool != true
            }
        }
        let done = ContinuousClock.now
        guard let first, !audio.isEmpty else { throw CloudFailure("Cartesia: no audio") }
        return SpokenRun(
            audio: audio, format: .pcm16(rate: voiceRate), firstAudioMs: started.ms(to: first), totalMs: started.ms(to: done))
    }
}

/// Speechify Simba 3.5 on `/v1/audio/stream`, raw PCM. The model is named: the default is 3.0.
public struct SpeechifyVoice: Voice {
    public static let address = URL(string: "https://api.speechify.ai")!
    public let key: String
    /// The voice Speechify's models page uses as its example; every catalog voice runs 3.5.
    public var voice = "geffen_32"
    public var model = "simba-3.5"
    public var base: URL

    public init(key: String, base: URL = SpeechifyVoice.address) {
        self.key = key
        self.base = base
    }

    func request(_ sentence: String) throws -> URLRequest {
        try .json(
            base.appending(path: "v1/audio/stream"), headers: ["Authorization": "Bearer \(key)"],
            body: [
                "input": sentence, "voice_id": voice, "model": model, "language": "en-US",
                "output_format": "pcm_\(voiceRate)",
            ])
    }

    public func speak(_ sentence: String) async throws -> SpokenRun {
        try await ByteStreamVoice(provider: "Speechify", request: request(sentence), format: .pcm16(rate: voiceRate)).speak()
    }
}
