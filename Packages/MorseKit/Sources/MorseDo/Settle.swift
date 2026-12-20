import CoreGraphics
import Foundation
import MorseContext
import MorseCore

/// After steps, the next look waits for the screen to settle, judged by comparing glances, as
/// all five Skydive clones do rather than sleeping a fixed time: a page that repaints late
/// (Chrome after an Accessibility press) would otherwise be seen as it was.
public enum Settle {
    public static let gap: Duration = .milliseconds(100)
    /// Nothing changed for this long after the steps: they changed nothing that shows.
    public static let quiet: Duration = .milliseconds(500)
    public static let longest: Duration = .milliseconds(1500)

    /// ScreenCaptureKit and AX can suspend past our deadline even when cancelled. A task
    /// group would wait for those calls to return. Stop accepting results at the deadline
    /// and cancel only this read-only work. A fresh privacy-checked observation still follows.
    static func bounded(
        clock: any Sleeper = RealSleeper(), work: @escaping @Sendable (ContinuousClock.Instant) async -> Bool
    ) async -> Bool? {
        guard !Task.isCancelled else { return nil }
        let start = clock.now
        let (results, output) = AsyncStream<Bool>.makeStream()
        let timer = Task {
            let left = longest - (clock.now - start)
            if left > .zero {
                do { try await clock.sleep(for: left) } catch { return }
            }
            output.finish()
        }
        let reader = Task {
            guard !Task.isCancelled, clock.now - start < longest else { return }
            let used = await work(start)
            output.yield(used)
            output.finish()
        }
        defer {
            reader.cancel()
            timer.cancel()
            output.finish()
        }
        var iterator = results.makeAsyncIterator()
        return await iterator.next()
    }

    /// Waits until the screen has changed from `before` (the last look) and then held still
    /// between two glances, or hasn't changed for `quiet`; at most `longest`, but for a glance
    /// already under way. Without glances (no Screen Recording, or a password in front) it waits
    /// three gaps.
    public static func wait(
        from before: Glance?, clock: any Sleeper, since: ContinuousClock.Instant? = nil,
        missingDelay: Duration = gap * 3, glance: () async -> Glance?
    ) async {
        let start = since ?? clock.now
        guard clock.now - start < longest, !Task.isCancelled else { return }
        guard var last = await glance() else {
            let left = longest - (clock.now - start)
            if left > .zero, missingDelay > .zero { try? await clock.sleep(for: min(missingDelay, left)) }
            return
        }
        var moved = before.map { last.differs(from: $0) } ?? true
        while clock.now - start < longest {
            do { try await clock.sleep(for: min(gap, longest - (clock.now - start))) } catch { return }
            guard !Task.isCancelled, clock.now - start < longest, let next = await glance() else { return }
            if let before, next.differs(from: before) { moved = true }
            if moved, !next.differs(from: last) { return }
            if !moved, clock.now - start >= quiet { return }
            last = next
        }
    }
}

extension MacObserver {
    public func settle(after seen: Sight) async {
        _ = await waitForChanges(after: seen)
    }

    /// Whether the window stream supplied the glances, for the live comparison.
    package func waitForChanges(after seen: Sight) async -> Bool {
        await Settle.bounded { start in
            await self.sampleChanges(after: seen, since: start)
        } ?? false
    }

    private func sampleChanges(after seen: Sight, since start: ContinuousClock.Instant) async -> Bool {
        if watchWindows, let target = seen.settleWindow,
            await WindowWatch.settle(target, after: seen, observer: self, since: start)
        {
            return true
        }
        guard !Task.isCancelled, ContinuousClock.now - start < Settle.longest else { return false }
        let point = seen.geometry.map { CGPoint(x: $0.display.midX, y: $0.display.midY) }
        let before = seen.frame.flatMap(Glance.init(jpeg:))
        await Settle.wait(from: before, clock: RealSleeper(), since: start) {
            // Nothing is captured while a password shows, not even a glance: the next look refuses.
            (try? await check()) == nil ? nil : await Glance.take(showing: point)
        }
        return false
    }
}

extension AgentRun {
    /// A timed pause and the check for a stable screen can share the same time.
    /// Only the pause runs through the executor. Never overlap two input commands.
    func perform(_ command: AgentCommand, on sight: Sight, tally: ReplyTally) async throws -> String {
        guard case .wait = command, let target = tally.settleTarget(sight) else {
            return try await executor.perform(command, on: sight)
        }
        async let stable: Void = observer.settle(after: target)
        let effect = try await executor.perform(command, on: sight)
        await stable
        try Task.checkCancellation()
        return effect
    }
}
