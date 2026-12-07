import Foundation

/// The network, behind a protocol so tests can stand in for it.
public protocol HTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// The reply's lines as they arrive, for streamed (server-sent event)
    /// replies. Defaults to `send`, split into lines once it's all there.
    func lines(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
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

/// What a streamed reply tells the adapter, one server-sent event at a time.
enum StreamEvent {
    /// More of the reply's text. Empty pieces are never passed on.
    case text(String)
    /// The reply is over, and nothing about how it ended is a problem.
    case done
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
    /// when the first piece of text arrives: the provider has started writing.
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
                if payload == "[DONE]" { break }
                guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any]
                else { continue }
                switch try event(json) {
                case .text(let piece) where !piece.isEmpty:
                    if text.isEmpty { firstText() }
                    text += piece
                case .done: return text
                default: break
                }
            }
            if streamed { return text }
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

    static func request(_ url: URL, headers: [String: String], body: [String: Any]) throws -> URLRequest {
        // The pipeline gives up sooner (4s); this only stops a request outliving it.
        var request = URLRequest(url: url, timeoutInterval: 5)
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
