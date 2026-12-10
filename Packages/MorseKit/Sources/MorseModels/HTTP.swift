import Foundation

/// The network, behind a protocol so tests can stand in for it.
public protocol HTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// The reply's lines as they arrive, for streamed (server-sent event)
    /// replies. Defaults to `send`, split into lines once it's all there.
    func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
    /// The reply's bytes in pieces as they arrive, for streamed audio. A connection that
    /// drops before the reply ends throws. Defaults to `send`, in one piece.
    func chunks(_ request: URLRequest) async throws -> (AsyncThrowingStream<Data, any Error>, HTTPURLResponse)
}

extension HTTP {
    public func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse) {
        let (data, response) = try await send(request)
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        return (
            AsyncThrowingStream { continuation in
                for line in lines { continuation.yield(line) }
                continuation.finish()
            }, response
        )
    }
}

extension HTTP {
    public func chunks(_ request: URLRequest) async throws -> (AsyncThrowingStream<Data, any Error>, HTTPURLResponse) {
        let (data, response) = try await send(request)
        return (
            AsyncThrowingStream { continuation in
                continuation.yield(data)
                continuation.finish()
            }, response
        )
    }
}

extension URLSession {
    /// What cleanup requests go through. Nothing kept: no disk cache, no cookies sent or
    /// stored. No redirects: a provider (or a typed "Other" server) that answers with one
    /// gets the 3xx back as an error, so the text and the key never follow it to a host
    /// the user didn't pick (docs/security/threat-model.md).
    public static let cleanup: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration, delegate: RefuseRedirects(), delegateQueue: nil)
    }()
}

/// Answers every redirect with "don't follow it".
final class RefuseRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}

extension URLSession: HTTP {
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    public func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse) {
        let (bytes, response) = try await bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        // `bytes.lines` is a sequence with a non-Sendable iterator; hand the
        // lines over through a stream, and stop reading if the caller does.
        let stream = AsyncThrowingStream<String, any Error> { continuation in
            let reader = Task {
                do {
                    for try await line in bytes.lines { continuation.yield(line) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
        return (stream, http)
    }
}

extension URLSession {
    /// Bytes are handed on in pieces of at least this many (about 40 ms of 24 kHz speech),
    /// and whatever is left at the end.
    static let chunkSize = 2048

    public func chunks(_ request: URLRequest) async throws -> (AsyncThrowingStream<Data, any Error>, HTTPURLResponse) {
        let (bytes, response) = try await bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let stream = AsyncThrowingStream<Data, any Error> { continuation in
            let reader = Task {
                do {
                    var piece = Data()
                    piece.reserveCapacity(Self.chunkSize)
                    for try await byte in bytes {
                        piece.append(byte)
                        if piece.count >= Self.chunkSize {
                            continuation.yield(piece)
                            piece = Data()
                            piece.reserveCapacity(Self.chunkSize)
                        }
                    }
                    if !piece.isEmpty { continuation.yield(piece) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
        return (stream, http)
    }
}

/// What one server-sent event of a streamed reply holds.
struct StreamEvent {
    /// More of the reply's text, maybe empty.
    var text = ""
    /// The model is thinking out loud (reasoning or thinking deltas), which
    /// counts as having started: it isn't stuck in the queue.
    var thinking = false
    /// The model said it has finished, and nothing about how is a problem.
    /// A stream that stops without this was cut off: its text is never used.
    var ended = false
    /// Pieces of tool calls (ADR 0043).
    var tools: [ToolPiece] = []
}

extension HTTP {
    /// Sends `body` as JSON and returns the reply's JSON, turning network and
    /// HTTP failures into `CleanupError`s. Never logs bodies: they hold what
    /// the user said.
    /// `refine` can name a provider-specific reason from the status and the
    /// server's error message before the usual mapping applies.
    func postJSON(
        _ url: URL, headers: [String: String], body: [String: Any],
        refine: (_ status: Int, _ message: String) -> CleanupError? = { _, _ in nil }
    ) async throws -> [String: Any] {
        let request = try Self.request(url, headers: headers, body: body)
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await send(request)
        } catch let error as URLError {
            throw CleanupError(error)
        }
        try Self.check(response.statusCode, data, refine: refine)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CleanupError.unusable
        }
        return json
    }

    /// Sends `body` as JSON asking for a streamed reply, and returns the
    /// reply's text. `event` reads each server-sent event's JSON; `whole`
    /// reads the reply instead when the server sent it all at once (some
    /// OpenAI-compatible servers ignore `stream`). `firstText` is called once,
    /// when the first piece of text or thinking arrives: the provider has
    /// started writing.
    func postStreaming(
        _ url: URL, headers: [String: String], body: [String: Any],
        refine: (_ status: Int, _ message: String) -> CleanupError? = { _, _ in nil },
        event: ([String: Any]) throws -> StreamEvent?,
        whole: ([String: Any]) throws -> String,
        firstText: @Sendable () -> Void
    ) async throws -> String {
        let request = try Self.request(url, headers: headers, body: body)
        do {
            let (lines, response) = try await self.lines(request)
            guard (200..<300).contains(response.statusCode) else {
                var data = Data()
                for try await line in lines { data.append(contentsOf: line.utf8) }
                try Self.check(response.statusCode, data, refine: refine)
                throw CleanupError.server(response.statusCode)
            }
            var text = ""
            var started = false
            var streamed = false
            var other = Data()
            for try await line in lines {
                guard line.hasPrefix("data:") else {
                    // `event:` names and `:` comments carry nothing the data
                    // lines don't; anything else is a reply sent all at once.
                    if !line.hasPrefix("event:"), !line.hasPrefix(":") { other.append(contentsOf: line.utf8) }
                    continue
                }
                streamed = true
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { return text }
                guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                    let event = try event(json)
                else { continue }
                if !started, event.thinking || !event.text.isEmpty {
                    started = true
                    firstText()
                }
                text += event.text
                if event.ended { return text }
            }
            // Stopped early: cancelled (a backup won, or time ran out) or the
            // connection dropped. Half a reply would lose what the user said.
            try Task.checkCancellation()
            if streamed { throw CleanupError.unusable }
            guard let json = try? JSONSerialization.jsonObject(with: other) as? [String: Any] else {
                throw CleanupError.unusable
            }
            let reply = try whole(json)
            if !reply.isEmpty { firstText() }
            return reply
        } catch let error as URLError {
            throw CleanupError(error)
        }
    }

    /// `timeout`: how long the connection may sit with nothing arriving. Cleanup's pipeline
    /// gives up sooner (4 s), so 5 s only stops a request outliving it.
    static func request(
        _ url: URL, headers: [String: String], body: [String: Any], timeout: TimeInterval = 5
    ) throws -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Throws the `CleanupError` for a status that isn't success.
    static func check(
        _ status: Int, _ data: Data, refine: (_ status: Int, _ message: String) -> CleanupError?
    ) throws {
        if !(200..<300).contains(status), let reason = refine(status, errorMessage(data)) {
            throw reason
        }
        switch status {
        case 200..<300: break
        case 401, 403: throw CleanupError.badKey
        case 404: throw CleanupError.badModel
        case 429, 529: throw CleanupError.busy
        default: throw CleanupError.server(status)
        }
    }
}

extension HTTP {
    /// `error.message` from an OpenAI-style error body, or "". It's the
    /// server's text, never the user's, and is only matched, not logged.
    static func errorMessage(_ data: Data) -> String {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?["error"] as? [String: Any])?["message"] as? String ?? ""
    }
}

extension CleanupError {
    init(_ error: URLError) {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            self = .offline
        case .timedOut: self = .timeout
        case .cancelled: self = .timeout
        default: self = .unreachable
        }
    }
}
