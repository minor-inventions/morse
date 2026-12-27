/// One text reply that may be asked for before routing has finished. However the two race, `ask` runs once,
/// and its result reaches only whoever waits for `value()`: dropped or cancelled, it leaves no trace.
@MainActor
public final class EarlyReply<Reply: Sendable> {
    private let ask: @MainActor () async throws -> Reply
    private var asking: Task<Reply, any Error>?
    private var cancelled = false

    public init(ask: @escaping @MainActor () async throws -> Reply) { self.ask = ask }

    public func start() {
        guard !cancelled, asking == nil else { return }
        asking = Task { [ask] in
            try Task.checkCancellation()
            return try await ask()
        }
    }

    /// The reply, asked for now if it wasn't already.
    public func value() async throws -> Reply {
        start()
        guard let asking else { throw CancellationError() }
        return try await withTaskCancellationHandler {
            try await asking.value
        } onCancel: {
            asking.cancel()
        }
    }

    /// Nothing is asked for after this.
    public func cancel() {
        cancelled = true
        asking?.cancel()
    }
}
