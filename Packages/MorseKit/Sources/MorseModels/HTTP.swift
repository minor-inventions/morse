import Foundation

/// The network, behind a protocol so tests can stand in for it.
public protocol HTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: HTTP {
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

extension HTTP {
    /// Sends `body` as JSON and returns the reply's JSON, turning network and
    /// HTTP failures into `CleanupError`s. Never logs bodies: they hold what
    /// the user said.
    func postJSON(_ url: URL, headers: [String: String], body: [String: Any]) async throws -> [String: Any] {
        // The pipeline gives up sooner (4s); this only stops a request outliving it.
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await send(request)
        } catch let error as URLError {
            throw CleanupError(error)
        }
        switch response.statusCode {
        case 200..<300: break
        case 401, 403: throw CleanupError.badKey
        case 404: throw CleanupError.badModel
        case 429, 529: throw CleanupError.busy
        default: throw CleanupError.server(response.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CleanupError.unusable
        }
        return json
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
