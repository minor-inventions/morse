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

extension HTTP {
    /// `timeout`: how long the connection may sit with nothing arriving. Cleanup's pipeline
    /// gives up sooner (4 s), so 5 s only stops a request outliving it.
    public static func request(
        _ url: URL, headers: [String: String], body: [String: Any], timeout: TimeInterval = 5
    ) throws -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }
}

extension CleanupError {
    public init(_ error: URLError) {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            self = .offline
        case .timedOut: self = .timeout
        case .cancelled: self = .timeout
        default: self = .unreachable
        }
    }
}
