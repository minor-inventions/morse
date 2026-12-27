import Foundation

/// Does a cloud cleanup's network setup while the user is still talking: opens the
/// connection (`Warmup`) and, for OpenRouter, loads the public lists that pick a route.
/// Sends no text, context or key. Nothing waits for it: if it fails, or isn't done when the
/// cleanup is ready to send, the cleanup does its own setup, as it would without one.
@MainActor
public final class CleanupWarmup {
    /// Quick taps share one. Long enough to outlast a failed `HEAD`, short enough that the
    /// connection (providers keep an idle one for a minute or more) is still open after it.
    static let interval: Duration = .seconds(10)

    private var last: (address: URL, at: ContinuousClock.Instant)?
    private var running: Task<Void, Never>?

    public init() {}

    /// Call on key-down, only for a take whose text may go to cleanup. Returns at once.
    /// The task is for tests.
    @discardableResult
    public func start(_ settings: CleanupSettings, now: ContinuousClock.Instant = .now) -> Task<Void, Never>? {
        guard let warmup = settings.warmup() else { return nil }
        if let last, last.address == warmup.address, last.at.duration(to: now) < Self.interval { return nil }
        last = (warmup.address, now)
        running?.cancel()
        let task = Task.detached { await warmup.work() }
        running = task
        return task
    }

    /// Call just before the cleanup's first request. One stuck on a network that has since
    /// come back would otherwise hold that request on its dead connection.
    public func stop() {
        running?.cancel()
        running = nil
    }
}
