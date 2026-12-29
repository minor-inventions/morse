import Foundation
import Synchronization

/// One active benchmark request. Only the picture can be reused, never old AX handles.
/// Until a cheaper freshness signal is proven, compare against a complete fresh read.
public final class LookAhead: Observer {
    public enum Outcome: String, Sendable {
        case reused, expired, unverified, failed, unused
    }

    public let observer: any Observer
    public let started: ContinuousClock.Instant
    public static let freshest: Duration = .seconds(2)
    private struct Pending {
        let task: Task<Sight, any Error>
        var claimed = false
    }
    private let first: Mutex<Pending?>
    private let now: @Sendable () -> ContinuousClock.Instant
    private let report: @Sendable (Outcome) -> Void

    public convenience init(
        _ observer: any Observer, clock: ContinuousClock = ContinuousClock(),
        report: @escaping @Sendable (Outcome) -> Void = { _ in }
    ) {
        self.init(observer, started: clock.now, report: report)
    }

    init(
        _ observer: any Observer, started: ContinuousClock.Instant,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }, report: @escaping @Sendable (Outcome) -> Void
    ) {
        self.observer = observer
        self.report = report
        self.started = started
        self.now = now
        first = Mutex(Pending(task: Task { try await observer.observe() }))
    }

    private func take() -> Task<Sight, any Error>? {
        first.withLock { pending in
            guard pending?.claimed == false else { return nil }
            pending?.claimed = true
            return pending?.task
        }
    }

    private func checkActive() throws {
        try Task.checkCancellation()
        guard first.withLock({ $0 != nil }) else { throw CancellationError() }
    }

    public func observe() async throws -> Sight {
        try Task.checkCancellation()
        guard let early = take() else { return try await observer.observe() }
        var outcome = Outcome.failed
        defer {
            first.withLock { $0 = nil }
            report(outcome)
        }
        if now() - started >= Self.freshest { early.cancel() }
        let result = await withTaskCancellationHandler {
            await early.result
        } onCancel: {
            early.cancel()
        }
        try checkActive()
        try await observer.check()
        try checkActive()
        var current = try await observer.observe()
        try checkActive()
        try await observer.check()
        try checkActive()
        if now() - started >= Self.freshest {
            outcome = .expired
        } else if case .success(let previous) = result {
            if Self.matches(previous, current) {
                current.picture = previous.picture
                outcome = .reused
            } else {
                outcome = .unverified
            }
        }
        return current
    }

    static func matches(_ old: Sight, _ new: Sight) -> Bool {
        guard let focus = old.lookFocus, !focus.secure, focus == new.lookFocus,
            let frame = old.windowFrame, !frame.isEmpty, focus.window == frame, frame == new.windowFrame,
            old.pid != nil, old.pid == new.pid, old.app == new.app, old.window == new.window,
            old.front == nil, new.front == nil, old.gaps.isEmpty, new.gaps.isEmpty,
            !old.partial, !new.partial, old.controls == new.controls, old.words == new.words,
            old.page == new.page, old.resumeWindow == new.resumeWindow,
            let picture = old.picture, !picture.jpeg.isEmpty, picture == new.picture
        else { return false }
        return true
    }

    public func observeControls() async throws -> Sight {
        cancel()
        return try await observer.observeControls()
    }

    public func observeBrowser() async throws -> Sight {
        cancel()
        return try await observer.observeBrowser()
    }

    deinit {
        // A run stopped before its first look never took this one.
        cancel()
    }

    public func follow(_ target: OpenTarget) async {
        // A correction after a quick open needs the new app, not the early frame.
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
        let pending = first.withLock { pending in
            defer { pending = nil }
            return pending
        }
        pending?.task.cancel()
        if pending?.claimed == false { report(.unused) }
    }
}
