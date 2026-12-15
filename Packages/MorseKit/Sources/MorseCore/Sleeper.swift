/// How Morse's own timers wait: a mark's linger, the cleanup backup, a timeout. The app
/// always uses `.real` (`Task.sleep` and `ContinuousClock`); tests pass a clock they move
/// by hand, so what a timer decides never depends on how fast the test machine is
/// (ADR 0073).
public protocol Sleeper: Sendable {
    /// Waits `duration`, or throws `CancellationError` if the task is cancelled first.
    func sleep(for duration: Duration) async throws
    /// The time on this clock, for measuring how long something took.
    var now: ContinuousClock.Instant { get }
}

/// `Task.sleep` and the continuous clock: what the app runs on.
public struct RealSleeper: Sleeper {
    public init() {}
    public func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
    public var now: ContinuousClock.Instant { .now }
}

extension Sleeper where Self == RealSleeper {
    public static var real: RealSleeper { RealSleeper() }
}
