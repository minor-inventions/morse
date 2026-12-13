import Foundation
import Network

/// A one-shot listener for the browser redirect. Bound only to IPv4 loopback, on an
/// OS-assigned port, from an explicit sign-in until a response, cancellation or timeout.
@MainActor
final class ChatGPTLoopback {
    typealias Reply = (ChatGPTAuthorization, URL)
    private var pending: CheckedContinuation<Reply, any Error>?
    private var attempt: ChatGPTAuthorization?
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    func authorize(
        hostID: UUID, clientID: String?, idTokenHint: String?, requestConsent: Bool = false,
        open: @escaping @MainActor @Sendable (URL) -> Bool
    ) async throws -> Reply {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        guard let listener = try? NWListener(using: parameters) else { throw ChatGPTError.browser }
        let timeout = Task {
            try await Task.sleep(for: .seconds(180))
            finish(.failure(ChatGPTError.browser))
        }
        defer {
            timeout.cancel()
            listener.cancel()
            for connection in connections.values { connection.cancel() }
            connections.removeAll()
            attempt = nil
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    Task { @MainActor in
                        guard let self, self.pending != nil else { return }
                        switch state {
                        case .ready:
                            guard self.attempt == nil, let port = listener?.port else { return }
                            let redirect = URL(string: "http://127.0.0.1:\(port.rawValue)/auth/callback")!
                            let flow = ChatGPTAuthorization(
                                hostID: hostID, redirect: redirect, clientID: clientID, idTokenHint: idTokenHint,
                                requestConsent: requestConsent)
                            self.attempt = flow
                            if !open(flow.url) { self.finish(.failure(ChatGPTError.browser)) }
                        case .failed: self.finish(.failure(ChatGPTError.browser))
                        default: break
                        }
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    Task { @MainActor in
                        guard let self, self.pending != nil, self.connections.count < 8 else {
                            return connection.cancel()
                        }
                        self.connections[ObjectIdentifier(connection)] = connection
                        connection.start(queue: .main)
                        self.receive(connection, previous: Data())
                    }
                }
                listener.start(queue: .main)
            }
        } onCancel: {
            Task { @MainActor in self.cancel() }
        }
    }

    private func receive(_ connection: NWConnection, previous: Data) {
        let limit = 16_384
        connection.receive(minimumIncompleteLength: 1, maximumLength: limit - previous.count) {
            [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, self.pending != nil else { return connection.cancel() }
                let request = previous + (data ?? Data())
                if request.range(of: Data("\r\n\r\n".utf8)) == nil && request.count < limit && !complete && error == nil
                {
                    return self.receive(connection, previous: request)
                }
                self.connections[ObjectIdentifier(connection)] = nil
                guard let attempt = self.attempt,
                    let url = attempt.callback(from: String(decoding: request, as: UTF8.self))
                else {
                    return connection.cancel()
                }
                let response =
                    "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\n"
                    + "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
                    + "Return to Morse to finish signing in. You can close this tab."
                connection.send(
                    content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                self.finish(.success((attempt, url)))
            }
        }
    }

    func cancel() { finish(.failure(CancellationError())) }

    private func finish(_ result: Result<Reply, any Error>) {
        let reply = pending
        pending = nil
        reply?.resume(with: result)
    }
}
