import Foundation
import MorseCore

/// Fish Audio's voices, with the user's own key: the assistant's answers spoken in the
/// cloud (docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md). Only the
/// text of each sentence goes, with the voice's ID; never the question, the screen or
/// audio. Off until the user picks it and saves a key.
///
/// One HTTP request per sentence to `/v1/tts`, answered as raw 16-bit PCM over chunked
/// transfer, so the first piece plays while Fish is still making the rest. Through the
/// ephemeral, no-redirect session cleanup uses (ADR 0008). Logs timings and sizes, never
/// the text, the audio or the key.
public actor FishAudioVoice: TextToSpeech {
    static let account = "fish-audio"
    public nonisolated let name = "Fish Audio"
    public static let address = URL(string: "https://api.fish.audio")!
    /// Fish's recommended model, which its docs say is faster than S2.1 Pro, and the one
    /// requests without a model fall back to.
    public static let model = "s3-pro"
    /// A public English voice from Fish's library, the one its docs use in examples. The
    /// user can paste any voice's ID, or pick one of their own.
    public static let defaultVoice = "9a9cf47702da476aa4629e2506d4a857"
    /// The rate Kokoro speaks at too, so falling back mid-answer doesn't restart the speaker.
    public static let sampleRate = 24_000

    private let key: String
    private let voiceID: String
    private let base: URL
    private let http: any HTTP
    private static let log = Log.make("voice")

    /// `voiceID`: blank uses `defaultVoice`. `base` and `http` are for tests (a local server).
    public init(key: String, voiceID: String, base: URL = FishAudioVoice.address, http: any HTTP = URLSession.cleanup) {
        self.key = key
        let trimmed = voiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.voiceID = trimmed.isEmpty ? Self.defaultVoice : trimmed
        self.base = base
        self.http = http
    }

    public func speak(_ sentence: String) async throws -> SpokenAudio {
        var samples: [Float] = []
        for try await piece in stream(sentence) { samples += piece.samples }
        return SpokenAudio(samples: samples, sampleRate: Double(Self.sampleRate))
    }

    public nonisolated func stream(_ sentence: String) -> AsyncThrowingStream<SpokenAudio, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.fetch(sentence) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The request for one sentence: the text, the voice, raw PCM at `sampleRate`, and
    /// Fish's lowest-latency setting.
    func request(_ sentence: String) throws -> URLRequest {
        let body: [String: Any] = [
            "text": sentence,
            "reference_id": voiceID,
            "format": "pcm",
            "sample_rate": Self.sampleRate,
            "latency": "low",
            "normalize": true,
        ]
        return try URLSession.request(
            base.appending(path: "v1/tts"),
            headers: ["Authorization": "Bearer \(key)", "model": Self.model], body: body)
    }

    private func fetch(_ sentence: String, yield: (SpokenAudio) -> Void) async throws {
        let started = ContinuousClock.now
        let request = try request(sentence)
        var bytes = 0
        var first: Duration?
        do {
            let (chunks, response) = try await http.chunks(request)
            guard (200..<300).contains(response.statusCode) else {
                throw Self.error(status: response.statusCode)
            }
            var pcm = PCM16()
            for try await chunk in chunks {
                try Task.checkCancellation()
                bytes += chunk.count
                let samples = pcm.add(chunk)
                guard !samples.isEmpty else { continue }
                if first == nil { first = started.duration(to: .now) }
                yield(SpokenAudio(samples: samples, sampleRate: Double(Self.sampleRate)))
            }
            try Task.checkCancellation()
            // A reply with no audio isn't speech: an error page sent as 200, or nothing.
            guard bytes > 1 else { throw VoiceError.cutOff }
        } catch let error as URLError {
            guard error.code != .cancelled else { throw CancellationError() }
            Self.log.error(
                "Fish Audio: \(String(describing: Self.error(error)), privacy: .public) after \(bytes, privacy: .public) bytes"
            )
            throw Self.error(error)
        } catch let error as VoiceError {
            Self.log.error(
                "Fish Audio: \(String(describing: error), privacy: .public) after \(bytes, privacy: .public) bytes")
            throw error
        }
        // Sizes and timings only.
        Self.log.info(
            "Fish Audio: first audio \(first?.milliseconds ?? -1, privacy: .public) ms, \(bytes, privacy: .public) bytes in \(started.duration(to: .now).milliseconds, privacy: .public) ms"
        )
    }

    static func error(status: Int) -> VoiceError {
        switch status {
        case 401, 403: .badKey
        case 402: .noCredit
        case 429, 503: .busy
        default: .server(status)
        }
    }

    static func error(_ error: URLError) -> VoiceError {
        // A dropped connection mid-reply is a cut-off sentence; anything else, no network.
        error.code == .networkConnectionLost ? .cutOff : .offline
    }
}

/// Raw 16-bit little-endian mono PCM to floats, a piece at a time: a sample split across
/// two pieces waits for its second byte.
struct PCM16 {
    private var odd: UInt8?

    mutating func add(_ data: Data) -> [Float] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(data.count + 1)
        if let odd { bytes.append(odd) }
        bytes.append(contentsOf: data)
        odd = bytes.count % 2 == 1 ? bytes.removeLast() : nil
        var samples = [Float](repeating: 0, count: bytes.count / 2)
        for index in samples.indices {
            let value = Int16(bitPattern: UInt16(bytes[2 * index]) | UInt16(bytes[2 * index + 1]) << 8)
            samples[index] = Float(value) / 32768
        }
        return samples
    }
}

/// The voices in the user's own Fish Audio account (the ones they cloned or made), for
/// Settings to offer. Read with their key when they open the voice choice.
public enum FishAudioVoices {
    public struct Voice: Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
    }

    public static func mine(
        key: String, base: URL = FishAudioVoice.address, http: any HTTP = URLSession.cleanup
    ) async throws -> [Voice] {
        var components = URLComponents(url: base.appending(path: "model"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "self", value: "true"), URLQueryItem(name: "page_size", value: "100"),
            URLQueryItem(name: "sort_by", value: "created_at"),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 10)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await http.send(request)
        } catch let error as URLError {
            throw FishAudioVoice.error(error)
        }
        guard (200..<300).contains(response.statusCode) else { throw FishAudioVoice.error(status: response.statusCode) }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = json?["items"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let id = item["_id"] as? String, (item["type"] as? String ?? "tts") == "tts" else { return nil }
            let title = (item["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            return Voice(id: id, title: title)
        }
    }
}
