import Foundation

extension HTTP {
    /// Posts `body` asking for a streamed reply and yields the reply's text as it arrives,
    /// for Do it's planner, which acts on each command line as soon as it's whole. Unlike
    /// cleanup's `postStreaming`, text is passed on at once, and a reply cut off after some
    /// of it throws `.cutOff` only at the end. Never logs bodies: they hold the request and
    /// the screen.
    ///
    /// `event` reads each server-sent event's JSON; `whole` reads a reply sent all at once
    /// (some local servers ignore `stream`). Cancelling the task reading the stream cancels
    /// the request.
    func streamText(
        _ url: URL, headers: [String: String], body: [String: Any], timeout: TimeInterval, requireStop: Bool = false,
        cache: (@Sendable (PromptCache) -> Void)? = nil,
        event: @escaping @Sendable ([String: Any]) throws -> StreamEvent?,
        whole: @escaping @Sendable ([String: Any]) throws -> String
    ) -> AsyncThrowingStream<String, any Error> {
        let request: URLRequest
        do {
            request = try Self.request(url, headers: headers, body: body, timeout: timeout)
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: AssistantError.cutOff) }
        }
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    try await read(
                        request, into: continuation, requireStop: requireStop, cache: cache, event: event, whole: whole)
                    continuation.finish()
                } catch let error as URLError {
                    continuation.finish(
                        throwing: Task.isCancelled ? CancellationError() : AssistantError(CleanupError(error)))
                } catch let error as CleanupError {
                    continuation.finish(throwing: AssistantError(error))
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    private func read(
        _ request: URLRequest, into continuation: AsyncThrowingStream<String, any Error>.Continuation,
        requireStop: Bool, cache: (@Sendable (PromptCache) -> Void)?,
        event: ([String: Any]) throws -> StreamEvent?, whole: ([String: Any]) throws -> String
    ) async throws {
        let (lines, response) = try await self.lines(request)
        guard (200..<300).contains(response.statusCode) else {
            var data = Data()
            for try await line in lines { data.append(contentsOf: line.utf8) }
            try Self.check(response.statusCode, data) { status, _ in
                status == 403 && OpenRouterCatalog.handles(request.url) ? .refused : nil
            }
            throw CleanupError.server(response.statusCode)
        }
        var streamed = false
        var other = Data()
        for try await line in lines {
            guard line.hasPrefix("data:") else {
                if !line.hasPrefix("event:"), !line.hasPrefix(":") {
                    if requireStop, streamed, !line.isEmpty { throw AssistantError.cutOff }
                    other.append(contentsOf: line.utf8)
                }
                continue
            }
            if requireStop, !other.isEmpty { throw AssistantError.cutOff }
            streamed = true
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" {
                if requireStop { throw AssistantError.cutOff }
                return
            }
            guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else {
                if requireStop { throw AssistantError.cutOff }
                continue
            }
            guard let event = try event(json) else { continue }
            if let counts = event.cache { cache?(counts) }
            if !event.text.isEmpty { continuation.yield(event.text) }
            if event.ended { return }
        }
        try Task.checkCancellation()
        // A reply cut off before it ended.
        if streamed { throw AssistantError.cutOff }
        guard let json = try? JSONSerialization.jsonObject(with: other) as? [String: Any] else {
            throw AssistantError.cutOff
        }
        let reply = try whole(json)
        if !reply.isEmpty { continuation.yield(reply) }
    }
}
