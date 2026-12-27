import Foundation
import Synchronization

/// Only the newest pending snapshot needs writing. The worker never waits on the main actor,
/// so quitting or deleting history can safely wait for an in-flight write.
@MainActor
public final class HistoryWriter {
    private struct Job: Sendable {
        let revision: UInt
        let write: @Sendable () throws -> Void
        let onFailure: @MainActor @Sendable () -> Void
    }

    private let io = DispatchQueue(label: "Morse.history", qos: .utility)
    private nonisolated let pending = Mutex<Job?>(nil)
    private var revision: UInt = 0

    public init() {}

    public func schedule(
        _ write: @escaping @Sendable () throws -> Void,
        onFailure: @escaping @MainActor @Sendable () -> Void
    ) {
        revision &+= 1
        let job = Job(revision: revision, write: write, onFailure: onFailure)
        let enqueue = pending.withLock { waiting in
            let empty = waiting == nil
            waiting = job
            return empty
        }
        if enqueue { io.async { self.writePending() } }
    }

    private nonisolated func writePending() {
        let next = pending.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }
        guard let next else { return }
        do {
            try next.write()
        } catch {
            Task { @MainActor in
                if self.revision == next.revision { next.onFailure() }
            }
        }
    }

    /// Before deletion or a synchronous retry, discard any queued snapshot and stale errors.
    public func invalidate() {
        revision &+= 1
        pending.withLock { $0 = nil }
        flush()
    }

    public func flush() { io.sync {} }
}
