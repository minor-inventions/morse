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

    /// Waits until the screen has changed from `before` (the last look) and then held still
    /// between two glances, or hasn't changed for `quiet`; at most `longest`, but for a glance
    /// already under way. Without glances (no Screen Recording, or a password in front) it waits
    /// three gaps.
    public static func wait(from before: Glance?, clock: any Sleeper, glance: () async -> Glance?) async {
        let start = clock.now
        guard var last = await glance() else {
            let left = longest - (clock.now - start)
            if left > .zero { try? await clock.sleep(for: min(gap * 3, left)) }
            return
        }
        var moved = before.map { last.differs(from: $0) } ?? true
        while clock.now - start < longest {
            do { try await clock.sleep(for: min(gap, longest - (clock.now - start))) } catch { return }
            guard let next = await glance() else { return }
            if let before, next.differs(from: before) { moved = true }
            if moved, !next.differs(from: last) { return }
            if !moved, clock.now - start >= quiet { return }
            last = next
        }
    }
}

extension MacObserver {
    public func settle(after seen: Sight) async {
        let point = seen.geometry.map { CGPoint(x: $0.display.midX, y: $0.display.midY) }
        let before = seen.frame.flatMap(Glance.init(jpeg:))
        await Settle.wait(from: before, clock: RealSleeper()) {
            // Nothing is captured while a password shows, not even a glance: the next look refuses.
            (try? await check()) == nil ? nil : await Glance.take(showing: point)
        }
    }
}
