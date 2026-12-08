import Foundation
import Synchronization

/// One streaming session with Deepgram, paced like a microphone: the clip goes out in
/// 50 ms chunks at real-time speed, each chunk sent when the mic would have delivered
/// it. "End of audio" is the moment the last chunk goes out, which is the moment the
/// user lets go of the key. Nothing is kept: no audio, and the key is only ever put in
/// the request header.
struct Deepgram {
    enum Model: String, CaseIterable, Sendable {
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

        var isFlux: Bool { self == .fluxTurn || self == .fluxClose }
    }

    struct Run: Sendable {
        var transcript: String
        /// Handshake: TCP, TLS and the websocket upgrade. In the app this happens
        /// at key-down, while the user talks, so it isn't part of release → text.
        var connect: Duration
        /// End of audio → the final text (Nova: the `Finalize` reply; Flux: `EndOfTurn`,
        /// or the last result before the socket closed).
        var final: Duration?
        /// Flux only: end of audio → `EagerEndOfTurn`, the early guess an assistant
        /// can start a reply on.
        var eager: Duration?
        /// Nova only: Deepgram didn't mark a reply `from_finalize`, so the last final
        /// result counted instead (the run then waited out its timeout).
        var unflagged = false
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    let key: String
    let model: Model
    let keyterms: [String]
    /// 50 ms for Nova, like a mic buffer; 80 ms for Flux, the size its docs recommend.
    var chunk: Int { model.isFlux ? 1280 : 800 }
    static let wait = Duration.seconds(4)

    func url() -> URL {
        var parts = URLComponents()
        parts.scheme = "wss"
        parts.host = "api.deepgram.com"
        var query = [
            URLQueryItem(name: "encoding", value: "linear16"),
            URLQueryItem(name: "sample_rate", value: "16000"),
            // Keep this audio out of Deepgram's model training (the Model Improvement Program).
            URLQueryItem(name: "mip_opt_out", value: "true"),
        ]
        if model.isFlux {
            parts.path = "/v2/listen"
            query += [
                URLQueryItem(name: "model", value: "flux-general-en"),
                // Turns on EagerEndOfTurn, the early guess (Deepgram's docs suggest 0.3–0.5 to try).
                URLQueryItem(name: "eager_eot_threshold", value: "0.5"),
            ]
        } else {
            parts.path = "/v1/listen"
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

    func transcribe(_ samples: [Float]) async throws -> Run {
        var request = URLRequest(url: url())
        request.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
        let opener = Opener()
        let session = URLSession(configuration: .ephemeral, delegate: opener, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let socket = session.webSocketTask(with: request)

        let started = ContinuousClock.now
        socket.resume()
        guard await opener.opened() else {
            throw Failure(description: "Deepgram refused the connection (\(opener.reason())). Check the key.")
        }
        let connect = started.duration(to: .now)

        let ended = Mutex<ContinuousClock.Instant?>(nil)
        let model = self.model
        let sender = Task {
            try await Self.stream(samples, to: socket, model: model, chunk: chunk) { instant in ended.withLock { $0 = instant } }
        }
        defer { sender.cancel() }

        var finals: [String] = []
        var lastFinal: ContinuousClock.Instant?
        var flux = ""
        var final: ContinuousClock.Instant?
        var eager: ContinuousClock.Instant?
        var unflagged = false
        let deadline = ContinuousClock.now + .seconds(Double(samples.count) / 16_000) + Self.wait
        receiving: while ContinuousClock.now < deadline {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await Self.receive(socket, until: deadline)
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
                throw Failure(description: "Deepgram closed the stream: \(opener.reason()) \(error)")
            }
            let at = ContinuousClock.now
            guard case .string(let text) = message, let reply = Reply.parse(text) else { continue }
            if ProcessInfo.processInfo.environment["BENCH_TRACE"] != nil {
                let after = ended.withLock { $0 }.map { "\(ms($0.duration(to: at))) ms after end" } ?? "before end"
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
                throw Failure(description: "Deepgram: \(reply.description ?? text)")
            default: continue
            }
            if model == .fluxClose, ended.withLock({ $0 }) != nil { final = at }
        }
        sender.cancel()
        socket.cancel(with: .normalClosure, reason: nil)

        guard let end = ended.withLock({ $0 }) else { throw Failure(description: "The clip never finished sending") }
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
        _ samples: [Float], to socket: URLSessionWebSocketTask, model: Model, chunk: Int,
        ended: @Sendable (ContinuousClock.Instant) -> Void
    ) async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let seconds = { (count: Int) in Duration.seconds(Double(count) / 16_000) }
        var sent = 0
        while sent < samples.count {
            let next = min(sent + chunk, samples.count)
            try await clock.sleep(until: start + seconds(next))
            try await socket.send(.data(pcm(samples[sent..<next])))
            sent = next
        }
        ended(clock.now)
        switch model {
        case .nova3, .nova3Keyterms:
            try await socket.send(.string(#"{"type":"Finalize"}"#))
        case .fluxClose:
            try await socket.send(.string(#"{"type":"CloseStream"}"#))
        case .fluxTurn:
            // A quiet room, until the receiver stops this task.
            let quiet = pcm([Float](repeating: 0, count: chunk)[...])
            var at = start + seconds(sent)
            while !Task.isCancelled {
                at += seconds(chunk)
                try await clock.sleep(until: at)
                try await socket.send(.data(quiet))
            }
        }
    }

    private static func receive(_ socket: URLSessionWebSocketTask, until deadline: ContinuousClock.Instant)
        async throws -> URLSessionWebSocketTask.Message
    {
        try await withThrowingTaskGroup(of: URLSessionWebSocketTask.Message.self) { group in
            group.addTask { try await socket.receive() }
            group.addTask {
                try await ContinuousClock().sleep(until: deadline)
                throw Failure(description: "timed out")
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    /// 16-bit little-endian PCM, which is what `encoding=linear16` means.
    static func pcm(_ samples: ArraySlice<Float>) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let value = Int16(max(-1, min(1, sample)) * Float(Int16.max))
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
}

/// The fields of Deepgram's replies that the bench reads. Nova sends `Results` and
/// `Metadata`; Flux sends `Connected` and `TurnInfo`; either can send `Error`.
struct Reply: Decodable {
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

/// Tells when the websocket handshake finished, or why it didn't.
final class Opener: NSObject, URLSessionWebSocketDelegate, Sendable {
    private let state = Mutex<(done: Bool, ok: Bool, reason: String, waiter: CheckedContinuation<Bool, Never>?)>(
        (false, false, "", nil))

    func opened() async -> Bool {
        await withCheckedContinuation { continuation in
            let ready: Bool? = state.withLock { state in
                if state.done { return state.ok }
                state.waiter = continuation
                return nil
            }
            if let ready { continuation.resume(returning: ready) }
        }
    }

    func reason() -> String { state.withLock { $0.reason } }

    private func finish(_ ok: Bool, _ reason: String) {
        let waiter = state.withLock { state -> CheckedContinuation<Bool, Never>? in
            guard !state.done else { return nil }
            state.done = true
            state.ok = ok
            state.reason = reason
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: ok)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol: String?) {
        finish(true, "")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let status = (task.response as? HTTPURLResponse)?.statusCode
        finish(false, status.map { "HTTP \($0)" } ?? error?.localizedDescription ?? "closed")
    }
}
