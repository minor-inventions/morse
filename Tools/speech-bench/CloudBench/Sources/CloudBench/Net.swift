import Foundation
import Synchronization

/// One URLSession for the whole run, so a provider's second request reuses its first one's
/// connection, the way an app that keeps its session would. Nothing kept: no cache, no
/// cookies. Redirects aren't followed, so a key never goes to a host nobody picked.
public final class Net: NSObject, URLSessionTaskDelegate, URLSessionWebSocketDelegate, Sendable {
    public static let shared = Net()

    private let opens = Mutex<[Int: Opening]>([:])
    // `session` needs `self` as its delegate, so it's made once, on first use.
    private let made = Mutex<URLSession?>(nil)

    var session: URLSession {
        made.withLock { session in
            if let session { return session }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.timeoutIntervalForRequest = 30
            let made = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            session = made
            return made
        }
    }

    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }

    // MARK: HTTP

    /// The whole reply.
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CloudFailure("no HTTP reply") }
        return (data, http)
    }

    /// A streamed reply: the instant its first body byte arrived, and all of it. Throws the
    /// server's error for a non-2xx status.
    func streamBytes(_ request: URLRequest, provider: String) async throws -> (data: Data, first: ContinuousClock.Instant?) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw CloudFailure("no HTTP reply") }
        var data = Data()
        var first: ContinuousClock.Instant?
        for try await byte in bytes {
            if first == nil { first = .now }
            data.append(byte)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CloudFailure(provider: provider, status: http.statusCode, body: data)
        }
        return (data, first)
    }

    /// A streamed reply read a line at a time (NDJSON, server-sent events). `line` returns
    /// false to stop reading.
    func streamLines(
        _ request: URLRequest, provider: String, line: (String) throws -> Bool
    ) async throws {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw CloudFailure("no HTTP reply") }
        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes where body.count < 2000 { body.append(byte) }
            throw CloudFailure(provider: provider, status: http.statusCode, body: body)
        }
        for try await text in bytes.lines {
            guard try line(text) else { break }
        }
    }

    // MARK: WebSocket

    /// Opens a socket and waits for the handshake. Throws, with the HTTP status if there
    /// was one, when the server refuses.
    func openSocket(_ request: URLRequest, provider: String) async throws -> URLSessionWebSocketTask {
        let socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = 16 << 20
        let opening = Opening()
        opens.withLock { $0[socket.taskIdentifier] = opening }
        socket.resume()
        let (ok, reason) = await opening.wait()
        guard ok else {
            socket.cancel()
            throw CloudFailure("\(provider) refused the connection (\(reason)). Check the key.")
        }
        return socket
    }

    public func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol: String?) {
        opens.withLock { $0.removeValue(forKey: webSocketTask.taskIdentifier) }?.finish(true, "")
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let status = (task.response as? HTTPURLResponse)?.statusCode
        let reason = status.map { "HTTP \($0)" } ?? error?.localizedDescription ?? "closed"
        opens.withLock { $0.removeValue(forKey: task.taskIdentifier) }?.finish(false, reason)
    }
}

/// Waits for one socket's handshake.
final class Opening: Sendable {
    private let state = Mutex<(result: (Bool, String)?, waiter: CheckedContinuation<(Bool, String), Never>?)>((nil, nil))

    func wait() async -> (Bool, String) {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> (Bool, String)? in
                if let result = state.result { return result }
                state.waiter = continuation
                return nil
            }
            if let ready { continuation.resume(returning: ready) }
        }
    }

    func finish(_ ok: Bool, _ reason: String) {
        let waiter = state.withLock { state -> CheckedContinuation<(Bool, String), Never>? in
            guard state.result == nil else { return nil }
            state.result = (ok, reason)
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: (ok, reason))
    }
}

extension URLSessionWebSocketTask {
    /// The next message, or a timeout at `deadline`. `receive()` can't be cancelled, so a
    /// timeout closes the socket, which ends it (the caller is done with the socket then).
    func receive(until deadline: ContinuousClock.Instant) async throws -> Message {
        try await withThrowingTaskGroup(of: Message.self) { group in
            group.addTask { try await self.receive() }
            group.addTask {
                try await ContinuousClock().sleep(until: deadline)
                self.cancel(with: .goingAway, reason: nil)
                throw CloudFailure("timed out waiting for the final text")
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    /// The next text message as JSON (binary messages holding JSON count too).
    func receiveJSON(until deadline: ContinuousClock.Instant) async throws -> [String: Any] {
        while true {
            let text: String
            switch try await receive(until: deadline) {
            case .string(let string): text = string
            case .data(let data): text = String(decoding: data, as: UTF8.self)
            @unknown default: continue
            }
            if let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] { return json }
        }
    }

    func sendJSON(_ object: [String: Any]) async throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try await send(.string(String(decoding: data, as: UTF8.self)))
    }
}

extension URLRequest {
    /// A JSON POST.
    static func json(_ url: URL, headers: [String: String], body: [String: Any]) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }
}

/// A multipart/form-data body: text fields, then the audio file.
struct Multipart {
    let boundary = "bench-\(UUID().uuidString)"
    private(set) var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func field(_ name: String, _ value: String) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }

    mutating func file(_ name: String, filename: String, type: String, data: Data) {
        body.append(
            Data(
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: \(type)\r\n\r\n"
                    .utf8))
        body.append(data)
        body.append(Data("\r\n".utf8))
    }

    func finished() -> Data { body + Data("--\(boundary)--\r\n".utf8) }

    func request(_ url: URL, headers: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = finished()
        return request
    }
}

/// Sends a clip the way a microphone delivers it: `chunk` samples at a time, each when it
/// would have been spoken (`speed` 1). Tests run it faster. Returns the moment the last
/// chunk went out, which is the moment the key comes up.
public struct Pacer: Sendable {
    public var speed: Double

    public init(speed: Double = 1) { self.speed = speed }

    func stream(
        _ samples: [Float], chunk: Int, send: (ArraySlice<Float>) async throws -> Void
    ) async throws -> ContinuousClock.Instant {
        let clock = ContinuousClock()
        let start = clock.now
        var sent = 0
        while sent < samples.count {
            let next = min(sent + chunk, samples.count)
            try await clock.sleep(until: start + .seconds(Double(next) / 16_000 / speed))
            try await send(samples[sent..<next])
            sent = next
        }
        return clock.now
    }
}

extension Duration {
    public var ms: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}

extension ContinuousClock.Instant {
    /// Milliseconds from `self` to `later`, never negative (a reply that came before the
    /// clip ended counts as 0).
    func ms(to later: ContinuousClock.Instant) -> Double { max(0, duration(to: later).ms) }
}
