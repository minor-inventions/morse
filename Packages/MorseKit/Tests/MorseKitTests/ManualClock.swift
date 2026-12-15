import Foundation
import MorseCore
import Synchronization

/// A `Sleeper` whose time moves only when the test says so (ADR 0076). A timer in the app
/// code (a mark's linger, the cleanup backup, a timeout) waits here until `advance(by:)`
/// takes the clock past its deadline, so what it decides depends on order alone, never
/// on how busy or slow the test machine is.
final class ManualClock: Sleeper {
    private struct Waiter {
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }
    private struct State {
        var elapsed: Duration = .zero
        var waiters: [Int: Waiter] = [:]
        var cancelled: Set<Int> = []
        var nextID = 0
    }
    private let state = Mutex(State())
    private let start = ContinuousClock.now

    var now: ContinuousClock.Instant { start + state.withLock { $0.elapsed } }

    /// How many timers are waiting on this clock right now.
    var waiting: Int { state.withLock { $0.waiters.count } }

    func sleep(for duration: Duration) async throws {
        let id = state.withLock { state in
            defer { state.nextID += 1 }
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome: Result<Void, any Error>? = state.withLock { state in
                    if state.cancelled.remove(id) != nil { return .failure(CancellationError()) }
                    if duration <= .zero { return .success(()) }
                    state.waiters[id] = Waiter(deadline: state.elapsed + duration, continuation: continuation)
                    return nil
                }
                if let outcome { continuation.resume(with: outcome) }
            }
        } onCancel: {
            let waiter = state.withLock { state in
                guard let waiter = state.waiters.removeValue(forKey: id) else {
                    state.cancelled.insert(id)
                    return Waiter?.none
                }
                return waiter
            }
            waiter?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves time on by `duration`, waking every timer whose deadline it reaches. What they
    /// then do runs on their own tasks, in no promised order: wait for its effect. A timer that
    /// repeats (a window check) fires once per call however far time moves, so step it.
    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.elapsed += duration
            let due = state.waiters.filter { $0.value.deadline <= state.elapsed }
            for id in due.keys { state.waiters[id] = nil }
            return due.values.sorted { $0.deadline < $1.deadline }
        }
        for waiter in due { waiter.continuation.resume() }
    }

    /// Waits (in real time, briefly) until at least `count` timers are waiting, so an
    /// `advance` can't run before the timer it means to fire has started.
    func waitForTimers(_ count: Int = 1) async throws {
        for _ in 0..<2000 where waiting < count {
            try await Task.sleep(for: .milliseconds(5))  // timing-ok: polls for a condition, capped at 10 s
        }
        if waiting < count { throw TimedOut(what: "\(count) timer(s) on the manual clock, \(waiting) waiting") }
    }
}

struct TimedOut: Error, CustomStringConvertible {
    let what: String
    var description: String { "Timed out waiting for \(what)" }
}
