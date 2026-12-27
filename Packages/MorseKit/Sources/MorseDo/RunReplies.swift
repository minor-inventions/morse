import Synchronization

/// One session run. The composer submits on the main actor, while the planner and the
/// gate check for a change of plan off it. Only a new planner turn takes the words.
final class RunReplies: Sendable {
    @TaskLocal static var current: RunReplies?

    private struct State {
        var pending: [String] = []
        var closed = false
        var stopped = false
        var attempted: String?
        var reading: Task<Void, Never>?
    }
    private let state = Mutex(State())

    var attempted: String? { state.withLock { $0.attempted } }
    /// The attempt and a stop race under the same lock. Only one can win.
    func claimAttempt(app: String) -> Bool {
        state.withLock {
            guard !$0.stopped, $0.attempted == nil, $0.pending.isEmpty else { return false }
            $0.attempted = app
            return true
        }
    }

    func stop() -> String? {
        state.withLock {
            $0.stopped = true
            return $0.attempted
        }
    }

    var pending: Bool { state.withLock { !$0.pending.isEmpty } }

    func submit(_ text: String) -> Bool {
        let (accepted, reading) = state.withLock { state -> (Bool, Task<Void, Never>?) in
            guard !state.closed else { return (false, nil) }
            state.pending.append(text)
            return (true, state.reading)
        }
        reading?.cancel()
        return accepted
    }

    /// Only the planner stream is interruptible. The executor stays on the run's own
    /// task so a reply never cancels a click, drag or typing already under way.
    typealias Stream = AsyncThrowingStream<String, any Error>

    func listen(_ source: Stream) -> Stream {
        let (stream, output) = Stream.makeStream()
        let reading = Task {
            do {
                for try await piece in source {
                    if Task.isCancelled { break }
                    output.yield(piece)
                }
                output.finish()
            } catch {
                output.finish(throwing: Task.isCancelled ? nil : error)
            }
        }
        let interrupt = state.withLock {
            $0.reading = reading
            return !$0.pending.isEmpty
        }
        if interrupt { reading.cancel() }
        return stream
    }

    func stopListening() {
        let reading = state.withLock { state in
            defer { state.reading = nil }
            return state.reading
        }
        reading?.cancel()
    }

    func take() -> [String] {
        state.withLock { state in
            defer { state.pending.removeAll() }
            return state.pending
        }
    }

    /// Failures and stops end the run even when input was queued.
    func close() {
        state.withLock { $0.closed = true }
    }

    /// Either the reply wins and the run plans again, or the ending wins and the
    /// composer keeps the draft. Never acknowledge a reply after committing to finish.
    func finishIfEmpty() -> Bool {
        state.withLock {
            guard $0.pending.isEmpty else { return false }
            $0.closed = true
            return true
        }
    }
}
