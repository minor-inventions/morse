import Foundation
import MorseModelCore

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
        _ url: URL, headers: [String: String], body: [String: Any], limits: ReplyLimits = .cleanup,
        refine: (_ status: Int, _ message: String) -> CleanupError? = { _, _ in nil },
        event: ([String: Any]) throws -> StreamEvent?,
        whole: ([String: Any]) throws -> String,
        firstText: @Sendable () -> Void
    ) async throws -> String {
        let request = try Self.request(url, headers: headers, body: body, timeout: limits.quiet)
        do {
            let (lines, response) = try await self.lines(request)
            guard (200..<300).contains(response.statusCode) else {
                var data = Data()
                for try await line in lines { data.append(contentsOf: line.utf8) }
                try Self.check(response.statusCode, data) { status, message in
                    refine(status, message)
                        ?? (status == 403 && !limits.forbiddenMeansBadKey ? .server(status) : nil)
                }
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
                    if other.count > limits.bytes { throw CleanupError.unusable }
                    continue
                }
                streamed = true
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { return text }
                guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else {
                    throw CleanupError.unusable
                }
                guard let event = try event(json) else { continue }
                if !started, event.thinking || !event.text.isEmpty {
                    started = true
                    firstText()
                }
                text += event.text
                if text.utf8.count > limits.bytes { throw CleanupError.unusable }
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
