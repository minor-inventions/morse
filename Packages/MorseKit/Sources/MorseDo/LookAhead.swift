import Foundation
import Synchronization

/// The run's first look, started early (as the do-it key goes down) so the run doesn't wait
/// for it after the user stops talking; every later look is `observer`'s own. Nothing in it
/// leaves the Mac until the run sends its first turn, and a take that ends without a request
/// drops it. When the run takes it, a password showing by then fails it, as a fresh look would.
public final class LookAhead: Observer {
    public let observer: any Observer
    /// When the look started.
    public let started: ContinuousClock.Instant
    private let first: Mutex<Task<Sight, any Error>?>

    public init(_ observer: any Observer, clock: ContinuousClock = ContinuousClock()) {
        self.observer = observer
        started = clock.now
        first = Mutex(Task { try await observer.observe() })
    }

    /// A look this old when the key goes up is taken again: the screen may have moved on.
    public static let freshest: Duration = .seconds(2)

    public func observe() async throws -> Sight {
        let early = first.withLock { task in
            defer { task = nil }
            return task
        }
        guard let early else { return try await observer.observe() }
        let sight = try await withTaskCancellationHandler {
            try await early.value
        } onCancel: {
            early.cancel()
        }
        try await observer.check()
        return sight
    }

    public func follow(_ target: OpenTarget) async {
        await observer.follow(target)
    }

    public func settle(after seen: Sight) async {
        await observer.settle(after: seen)
    }

    public func check() async throws {
        try await observer.check()
    }

    /// The take ended without a request: the early look is dropped.
    public func cancel() {
        first.withLock { task in
            task?.cancel()
            task = nil
        }
    }
}
