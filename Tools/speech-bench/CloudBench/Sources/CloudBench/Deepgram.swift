import Foundation
import Synchronization

/// One streaming session with Deepgram, paced like a microphone: the clip goes out in
/// 50 ms chunks at real-time speed, each chunk sent when the mic would have delivered
/// it. "End of audio" is the moment the last chunk goes out, which is the moment the
/// user lets go of the key. Nothing is kept: no audio, and the key is only ever put in
/// the request header.
public struct Deepgram: Transcriber {
    public enum Model: String, CaseIterable, Sendable {
        /// Nova-3 on /v1/listen. After the last chunk Morse sends `Finalize`, the
        /// way the app would on key release, and waits for the reply marked `from_finalize`.
        case nova3 = "nova-3"
        /// Nova-3 with the eval's word list sent as keyterms.
        case nova3Keyterms = "nova-3+keyterms"
        /// Flux on /v2/listen, the turn-taking model. After the last chunk the "mic"
        /// keeps sending silence, as it would while someone waits for an answer, until
        /// Flux says the turn ended (`EndOfTurn`). This is the assistant case, not dictation.
        case fluxTurn = "flux-turn"
        /// Flux, with `CloseStream` sent right after the last chunk: the dictation case,
        /// where the key release already says the turn is over.
        case fluxClose = "flux-close"

        public var isFlux: Bool { self == .fluxTurn || self == .fluxClose }
    }

    /// Standalone benchmark only. The cloud command asks for confirmation separately.
    public static func benchmarkKey(
        hasRecordings: Bool, allowRecordedUpload: Bool, lookup: () -> String?
    ) throws -> String? {
        guard !hasRecordings || allowRecordedUpload else {
            throw CloudFailure(
                "This run would send recorded audio to Deepgram. Use --allow-recorded-upload to agree "
                    + "or --providers parakeet to run locally.")
        }
        return lookup()
    }

    public struct Run: Sendable {
        public var transcript: String
        /// Handshake: TCP, TLS and the websocket upgrade. In the app this happens
        /// at key-down, while the user talks, so it isn't part of release → text.
        public var connect: Duration
        /// End of audio → the final text (Nova: the `Finalize` reply; Flux: `EndOfTurn`,
        /// or the last result before the socket closed).
        public var final: Duration?
        /// Flux only: end of audio → `EagerEndOfTurn`, the early guess an assistant
        /// can start a reply on.
        public var eager: Duration?
        /// Nova only: Deepgram didn't mark a reply `from_finalize`, so the last final
        /// result counted instead (the run then waited out its timeout).
        public var unflagged = false
    }

    public static let address = URL(string: "wss://api.deepgram.com")!
    public let key: String
    public let model: Model
    public let keyterms: [String]
    public var base: URL
    public var pacer: Pacer

    public init(key: String, model: Model, keyterms: [String], base: URL = Deepgram.address, pacer: Pacer = Pacer()) {
        self.key = key
        self.model = model
        self.keyterms = keyterms
        self.base = base
        self.pacer = pacer
    }

    /// The bench's common shape: Flux's early guess goes in the note.
    public func transcribe(_ samples: [Float]) async throws -> HeardRun {
        let run = try await run(samples)
        guard let final = run.final else { throw CloudFailure("Deepgram: no final text") }
        var notes: [String] = []
        if let eager = run.eager { notes.append("eager \(Int(eager.ms)) ms") }
        if run.unflagged { notes.append("no from_finalize") }
        return HeardRun(
            text: run.transcript, finalMs: final.ms, connectMs: run.connect.ms,
            note: notes.isEmpty ? nil : notes.joined(separator: ", "))
    }
    /// 50 ms for Nova, like a mic buffer; 80 ms for Flux, the size its docs recommend.
    var chunk: Int { model.isFlux ? 1280 : 800 }
    static let wait = Duration.seconds(4)

    func url() -> URL {
        var parts = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        var query = [
            URLQueryItem(name: "encoding", value: "linear16"),
            URLQueryItem(name: "sample_rate", value: "16000"),
            // Keep this audio out of Deepgram's model training (the Model Improvement Program).
            URLQueryItem(name: "mip_opt_out", value: "true"),
        ]
        if model.isFlux {
            parts.path = base.path + "/v2/listen"
            query += [
                URLQueryItem(name: "model", value: "flux-general-en"),
                // Turns on EagerEndOfTurn, the early guess (Deepgram's docs suggest 0.3–0.5 to try).
                URLQueryItem(name: "eager_eot_threshold", value: "0.5"),
            ]
        } else {
            parts.path = base.path + "/v1/listen"
            query += [
                URLQueryItem(name: "model", value: "nova-3"),
                URLQueryItem(name: "channels", value: "1"),
                URLQueryItem(name: "smart_format", value: "true"),
                URLQueryItem(name: "punctuate", value: "true"),
                URLQueryItem(name: "interim_results", value: "false"),
            ]
            if model == .nova3Keyterms {
                query += keyterms.map { URLQueryItem(name: "keyterm", value: $0) }
            }
        }
        parts.queryItems = query
        return parts.url!
    }

    func request() -> URLRequest {
        var request = URLRequest(url: url())
        request.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    public func run(_ samples: [Float]) async throws -> Run {
        let started = ContinuousClock.now
        let socket = try await Net.shared.openSocket(request(), provider: "Deepgram")
        defer { socket.cancel(with: .normalClosure, reason: nil) }
        let connect = started.duration(to: .now)

        let ended = Mutex<ContinuousClock.Instant?>(nil)
        let model = self.model
        let sender = Task {
            try await Self.stream(samples, to: socket, model: model, chunk: chunk, pacer: pacer) { instant in
                ended.withLock { $0 = instant }
            }
        }
        defer { sender.cancel() }

        var finals: [String] = []
        var lastFinal: ContinuousClock.Instant?
        var flux = ""
        var final: ContinuousClock.Instant?
        var eager: ContinuousClock.Instant?
        var unflagged = false
        let deadline = ContinuousClock.now + .seconds(Double(samples.count) / 16_000 / pacer.speed) + Self.wait
        receiving: while ContinuousClock.now < deadline {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await socket.receive(until: deadline)
            } catch {
                // The socket closed: after CloseStream that's the end of the results.
                if model == .fluxClose || final != nil { break }
                // Deepgram says `from_finalize` "isn't guaranteed": then the last final
                // result after the audio ended is the finished text.
                if !model.isFlux, let lastFinal, let end = ended.withLock({ $0 }), lastFinal >= end {
                    final = lastFinal
                    unflagged = true
                    break
                }
                throw CloudFailure("Deepgram closed the stream: \(error)")
            }
            let at = ContinuousClock.now
            guard case .string(let text) = message, let reply = Reply.parse(text) else { continue }
            if ProcessInfo.processInfo.environment["BENCH_TRACE"] != nil {
                let after = ended.withLock { $0 }.map { "\(Int($0.duration(to: at).ms)) ms after end" } ?? "before end"
                print("    \(reply.type) \(reply.event ?? "") final=\(reply.isFinal ?? false) "
                    + "from_finalize=\(reply.fromFinalize ?? false), \(after)")
            }
            switch reply.type {
            case "Results":
                if reply.isFinal == true, let words = reply.channel?.alternatives.first?.transcript, !words.isEmpty {
                    finals.append(words)
                    lastFinal = at
                }
                if reply.fromFinalize == true {
                    final = at
                    break receiving
                }
            case "TurnInfo":
                if let words = reply.transcript { flux = words }
                if reply.event == "EagerEndOfTurn", eager == nil { eager = at }
                if reply.event == "EndOfTurn" {
                    final = at
                    break receiving
                }
            case "Metadata":
                break receiving
            case "Error":
                throw CloudFailure("Deepgram: \(reply.description ?? text)")
            default: continue
            }
            if model == .fluxClose, ended.withLock({ $0 }) != nil { final = at }
        }
        sender.cancel()
        socket.cancel(with: .normalClosure, reason: nil)

        guard let end = ended.withLock({ $0 }) else { throw CloudFailure("The clip never finished sending") }
        func since(_ instant: ContinuousClock.Instant?) -> Duration? {
            guard let instant, instant >= end else { return instant.map { _ in .zero } }
            return end.duration(to: instant)
        }
        let transcript = model.isFlux ? flux : finals.joined(separator: " ")
        return Run(
            transcript: transcript, connect: connect, final: since(final), eager: since(eager), unflagged: unflagged)
    }

    /// Sends the clip at the speed it was spoken, then what each model needs to finish.
    private static func stream(
        _ samples: [Float], to socket: URLSessionWebSocketTask, model: Model, chunk: Int, pacer: Pacer,
        ended: @Sendable (ContinuousClock.Instant) -> Void
    ) async throws {
        let clock = ContinuousClock()
        let end = try await pacer.stream(samples, chunk: chunk) { try await socket.send(.data(PCM.int16($0))) }
        ended(end)
        switch model {
        case .nova3, .nova3Keyterms:
            try await socket.send(.string(#"{"type":"Finalize"}"#))
        case .fluxClose:
            try await socket.send(.string(#"{"type":"CloseStream"}"#))
        case .fluxTurn:
            // A quiet room, until the receiver stops this task.
            let quiet = PCM.int16([Float](repeating: 0, count: chunk)[...])
            var at = end
            while !Task.isCancelled {
                at += .seconds(Double(chunk) / 16_000 / pacer.speed)
                try await clock.sleep(until: at)
                try await socket.send(.data(quiet))
            }
        }
    }
}

/// The fields of Deepgram's replies that the bench reads. Nova sends `Results` and
/// `Metadata`; Flux sends `Connected` and `TurnInfo`; either can send `Error`.
struct Reply: Decodable, Sendable {
    struct Channel: Decodable {
        struct Alternative: Decodable { let transcript: String }
        let alternatives: [Alternative]
    }
    let type: String
    let isFinal: Bool?
    let fromFinalize: Bool?
    let channel: Channel?
    let event: String?
    let transcript: String?
    let description: String?

    enum CodingKeys: String, CodingKey {
        case type, channel, event, transcript, description
        case isFinal = "is_final"
        case fromFinalize = "from_finalize"
    }

    static func parse(_ text: String) -> Reply? {
        try? JSONDecoder().decode(Reply.self, from: Data(text.utf8))
    }
}
