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
        let sight: Sight
        do {
            sight = try await withTaskCancellationHandler {
                try await early.value
            } onCancel: {
                early.cancel()
            }
        } catch {
            // Stopped: nothing more. Failed (a password manager closed while the user talked,
            // say): a look now may well work, as it would have at key up.
            try Task.checkCancellation()
            return try await observer.observe()
        }
        try await observer.check()
        return sight
    }

    deinit {
        // A run stopped before its first look never took this one.
        cancel()
    }

    public func follow(_ target: OpenTarget) async {
        // A correction after a quick open needs the new app, not the key-down frame.
        cancel()
        await observer.follow(target)
    }

    public func settle(after seen: Sight) async {
        await observer.settle(after: seen)
    }

    public func changed(after seen: Sight, within cap: Duration) async -> Bool {
        await observer.changed(after: seen, within: cap)
    }

    public func waitForPage(after seen: Sight) async -> PageLoad.Waited? {
        await observer.waitForPage(after: seen)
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
