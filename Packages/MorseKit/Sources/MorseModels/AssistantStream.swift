import Foundation

extension HTTP {
    /// Posts `body` asking for a streamed reply and yields the reply's text as it arrives,
    /// for the assistant, which speaks each sentence as soon as it's whole. Unlike
    /// cleanup's `postStreaming`, a long answer is fine and half an answer is still worth
    /// saying, so text is passed on at once and a reply cut off after some of it throws
    /// `.cutOff` only at the end. Never logs bodies: they hold the question and the screen.
    ///
    /// `event` reads each server-sent event's JSON; `whole` reads a reply sent all at once
    /// (some local servers ignore `stream`). Cancelling the task reading the stream cancels
    /// the request.
    func streamText(
        _ url: URL, headers: [String: String], body: [String: Any], timeout: TimeInterval,
        event: @escaping @Sendable ([String: Any]) throws -> StreamEvent?,
        whole: @escaping @Sendable ([String: Any]) throws -> String
    ) -> AsyncThrowingStream<String, any Error> {
        let events = streamEvents(url, headers: headers, body: body, timeout: timeout, event: event, whole: whole)
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    for try await case .text(let text) in events { continuation.yield(text) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    /// `streamText`, with the tools the brain called (ADR 0043): each call comes out whole,
    /// once the reply is over, in the order the brain made them.
    func streamEvents(
        _ url: URL, headers: [String: String], body: [String: Any], timeout: TimeInterval,
        event: @escaping @Sendable ([String: Any]) throws -> StreamEvent?,
        whole: @escaping @Sendable ([String: Any]) throws -> String
    ) -> AsyncThrowingStream<AssistantEvent, any Error> {
        let request: URLRequest
        do {
            request = try Self.request(url, headers: headers, body: body, timeout: timeout)
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: AssistantError.cutOff) }
        }
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    try await read(request, into: continuation, event: event, whole: whole)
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
        _ request: URLRequest, into continuation: AsyncThrowingStream<AssistantEvent, any Error>.Continuation,
        event: ([String: Any]) throws -> StreamEvent?, whole: ([String: Any]) throws -> String
    ) async throws {
        let (lines, response) = try await self.lines(request)
        guard (200..<300).contains(response.statusCode) else {
            var data = Data()
            for try await line in lines { data.append(contentsOf: line.utf8) }
            try Self.check(response.statusCode, data, refine: { _, _ in nil })
            throw CleanupError.server(response.statusCode)
        }
        var streamed = false
        var other = Data()
        var calls = ToolCalls()
        for try await line in lines {
            guard line.hasPrefix("data:") else {
                if !line.hasPrefix("event:"), !line.hasPrefix(":") { other.append(contentsOf: line.utf8) }
                continue
            }
            streamed = true
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" {
                for call in calls.whole { continuation.yield(.toolCall(call)) }
                return
            }
            guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                let event = try event(json)
            else { continue }
            if !event.text.isEmpty { continuation.yield(.text(event.text)) }
            for piece in event.tools { calls.add(piece) }
            if event.ended {
                for call in calls.whole { continuation.yield(.toolCall(call)) }
                return
            }
        }
        try Task.checkCancellation()
        // A reply cut off before it ended: its tool calls may be half written, so none runs.
        if streamed { throw AssistantError.cutOff }
        guard let json = try? JSONSerialization.jsonObject(with: other) as? [String: Any] else {
            throw AssistantError.cutOff
        }
        let reply = try whole(json)
        if !reply.isEmpty { continuation.yield(.text(reply)) }
    }
}

/// A piece of a tool call as it streams: its start (id and name) or more of its arguments.
enum ToolPiece: Equatable {
    case start(index: Int, id: String, name: String)
    case arguments(index: Int, String)
}

/// Tool calls put together from their pieces, by the index the provider gives each.
struct ToolCalls {
    private var calls: [Int: ToolCall] = [:]

    mutating func add(_ piece: ToolPiece) {
        switch piece {
        case .start(let index, let id, let name):
            var call = calls[index] ?? ToolCall(id: "", name: "", arguments: "")
            if !id.isEmpty { call.id = id }
            if !name.isEmpty { call.name = name }
            calls[index] = call
        case .arguments(let index, let more):
            calls[index, default: ToolCall(id: "", name: "", arguments: "")].arguments += more
        }
    }

    /// The calls with a name, in order; empty arguments read as `{}`, and a call a local
    /// server sent without an id gets one, so its result can name it.
    var whole: [ToolCall] {
        calls.sorted { $0.key < $1.key }.filter { !$0.value.name.isEmpty }.map { index, call in
            var call = call
            if call.arguments.trimmingCharacters(in: .whitespaces).isEmpty { call.arguments = "{}" }
            if call.id.isEmpty { call.id = "call_\(index)" }
            return call
        }
    }
}
