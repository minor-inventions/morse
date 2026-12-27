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
    private let writes = DispatchGroup()
    private nonisolated let pending = Mutex<Job?>(nil)
    private nonisolated let failedRevision = Mutex<UInt?>(nil)
    private var handledRevision: UInt?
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
        if enqueue { io.async(group: writes) { self.writePending() } }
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
            // Record the outcome before leaving the group. Quit can race the UI callback.
            failedRevision.withLock { $0 = next.revision }
            Task { @MainActor in
                guard self.revision == next.revision, self.handledRevision != next.revision else { return }
                next.onFailure()
            }
        }
    }

    /// Before deletion or a synchronous retry, discard any queued snapshot and stale errors.
    public func invalidate() {
        revision &+= 1
        pending.withLock { $0 = nil }
        io.sync {}
    }

    /// Quit owns the warning from here. A stalled disk must still allow Quit Anyway.
    public func flush(timeout: DispatchTimeInterval = .seconds(3)) async -> Bool {
        let deadline = DispatchTime.now() + timeout
        repeat {
            let latest = revision
            handledRevision = latest
            let drained = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async { [writes] in
                    done.resume(returning: writes.wait(timeout: deadline) == .success)
                }
            }
            guard drained else { return false }
            // A final event may have queued another write while the main actor was free.
            if revision == latest { return failedRevision.withLock { $0 != latest } }
        } while DispatchTime.now() < deadline
        return false
    }
}
