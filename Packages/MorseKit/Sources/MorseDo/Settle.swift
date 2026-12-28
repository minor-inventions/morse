import ApplicationServices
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

extension Settle {
    /// `wait MS`: true once the screen differs from `before` (the picture the planner planned
    /// from) and has held still between two glances, before `cap`. False when it never changed,
    /// or without glances (no Screen Recording, or a password in front): the timed pause decides.
    /// A loading page that shows no change waits out its cap, as the planner asked.
    public static func change(
        from before: Glance?, clock: any Sleeper, cap: Duration, glance: () async -> Glance?
    ) async -> Bool {
        guard let before else { return false }
        let start = clock.now
        var last: Glance?
        while clock.now - start < cap, !Task.isCancelled {
            guard let next = await glance() else { return false }
            if next.differs(from: before) {
                if let last, !next.differs(from: last) { return true }
                last = next
            } else {
                last = nil
            }
            let left = cap - (clock.now - start)
            guard left > .zero else { return false }
            do { try await clock.sleep(for: min(gap, left)) } catch { return false }
        }
        return false
    }
}

extension MacObserver {
    /// A pause can arrive during an existing wait or page load.
    func checkGlance() async throws {
        guard RunReplies.current?.paused != true else { throw CancellationError() }
        try await check()
    }

    public func settle(after seen: Sight) async {
        _ = await waitForChanges(after: seen)
    }

    public func waitForPage(after seen: Sight) async -> PageLoad.Waited? {
        guard AXIsProcessTrusted(), let pid = await current()?.pid else { return nil }
        // Signs already on at the look don't count. In another app (after `open`), every sign does.
        let before = pid == seen.pid ? seen.page ?? PageLoad.Signs(window: seen.window, controls: seen.controls) : nil
        let clock = RealSleeper()
        guard
            let waited = await PageLoad.wait(
                since: before, clock: clock,
                read: {
                    // Nothing more is read while a password shows: the next look refuses.
                    (try? await checkGlance()) == nil ? nil : PageLoad.read(pid: pid)
                })
        else { return nil }
        // The page is in: let it paint before the look.
        let point = seen.geometry.map { CGPoint(x: $0.display.midX, y: $0.display.midY) }
        await Settle.wait(from: nil, clock: clock) {
            (try? await checkGlance()) == nil ? nil : await Glance.take(showing: point)
        }
        return waited
    }

    public func changed(after seen: Sight, within cap: Duration) async -> Bool {
        let point = seen.geometry.map { CGPoint(x: $0.display.midX, y: $0.display.midY) }
        let before = seen.frame.flatMap(Glance.init(jpeg:))
        return await Settle.change(from: before, clock: RealSleeper(), cap: cap) {
            // Nothing is captured while a password shows, not even a glance.
            (try? await checkGlance()) == nil ? nil : await Glance.take(showing: point)
        }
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
            (try? await checkGlance()) == nil ? nil : await Glance.take(showing: point)
        }
        return false
    }
}

extension AgentRun {
    /// `wait MS` ends once the screen has changed from the picture and held still, or after MS,
    /// whichever comes first; never before a settle that steps earlier in the reply still need.
    /// Only the pause runs through the executor. Never overlap two input commands.
    func perform(_ command: AgentCommand, on sight: Sight, tally: ReplyTally) async throws -> String {
        guard case .wait(let ms) = command, executor.isLive else {
            return try await executor.perform(command, on: sight)
        }
        let (executor, observer, pending) = (self.executor, self.observer, tally.settleTarget(sight))
        let clock = ContinuousClock()
        let start = clock.now
        let (events, output) = AsyncStream<Waiting>.makeStream()
        // Unstructured, so a glance or capture stuck past the wait can't hold it up.
        let tasks = [
            Task {
                do { output.yield(.paused(try await executor.perform(command, on: sight))) } catch {
                    output.yield(.failed(error))
                }
            },
            Task { if await observer.changed(after: sight, within: .milliseconds(ms)) { output.yield(.changed) } },
            Task {
                if let pending { await observer.settle(after: pending) }
                output.yield(.settled)
            },
        ]
        return try await withTaskCancellationHandler {
            defer {
                tasks.forEach { $0.cancel() }
                output.finish()
            }
            var settled = false
            var ended: String?
            for await event in events {
                switch event {
                case .failed(let error): throw error
                case .settled: settled = true
                case .paused(let effect): ended = ended ?? effect
                case .changed:
                    let took = Int(((clock.now - start) / .milliseconds(1)).rounded())
                    ended = ended ?? "waited \(took) of \(ms) ms: the screen changed and settled"
                }
                if settled, let ended {
                    try Task.checkCancellation()
                    return ended
                }
            }
            try Task.checkCancellation()
            throw CancellationError()
        } onCancel: {
            tasks.forEach { $0.cancel() }
        }
    }

    private enum Waiting: Sendable {
        case paused(String), changed, settled, failed(any Error)
    }
}
