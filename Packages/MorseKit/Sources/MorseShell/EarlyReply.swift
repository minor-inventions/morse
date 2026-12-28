import Synchronization

/// One text reply that may be asked for before routing has finished. However the two race, `ask` runs once,
/// and its result reaches only whoever waits for `value()`: dropped or cancelled, it leaves no trace.
public final class EarlyReply<Reply: Sendable>: Sendable {
    private enum State {
        case waiting, cancelled
        case asking(Task<Reply, any Error>)
    }

    private let ask: @Sendable () async throws -> Reply
    private let state = Mutex(State.waiting)

    public init(ask: @escaping @Sendable () async throws -> Reply) { self.ask = ask }

    public func start() { _ = started() }

    private func started() -> Task<Reply, any Error>? {
        state.withLock { state in
            switch state {
            case .cancelled: return nil
            case .asking(let task): return task
            case .waiting:
                let task = Task { [ask] in
                    try Task.checkCancellation()
                    return try await ask()
                }
                state = .asking(task)
                return task
            }
        }
    }

    /// The reply, asked for now if it wasn't already.
    public func value() async throws -> Reply {
        guard let asking = started() else { throw CancellationError() }
        return try await withTaskCancellationHandler {
            try await asking.value
        } onCancel: {
            asking.cancel()
        }
    }

    /// Nothing is asked for after this.
    public func cancel() {
        state.withLock { state in
            if case .asking(let task) = state { task.cancel() }
            state = .cancelled
        }
    }
}
