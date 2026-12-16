/// Cancelling one dictation must release its paste deadline without cancelling a
/// token rotation or model load that other requests still need. A plain await on
/// Task.value would keep the cancelled caller suspended until that work finishes.
package func waitForSharedModelWork<Value: Sendable>(_ task: Task<Value, any Error>) async throws -> Value {
    try Task.checkCancellation()
    let (stream, continuation) = AsyncStream<Result<Value, any Error>>.makeStream()
    Task<Void, Never> {
        continuation.yield(await task.result)
        continuation.finish()
    }
    for await result in stream {
        try Task.checkCancellation()
        return try result.get()
    }
    throw CancellationError()
}
