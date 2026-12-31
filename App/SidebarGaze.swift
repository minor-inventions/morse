import MorseText
import SwiftUI

/// The window supplies local hover events. Only the companion observes this state.
/// Keep a bounded direction, never a trail of pointer locations.
@MainActor @Observable final class SidebarGaze {
    nonisolated static let space = "Morse sidebar"
    @ObservationIgnored var center: CGPoint?
    private(set) var pose: CompanionMotion.Pose?

    @ObservationIgnored private var motion = CompanionMotion()
    @ObservationIgnored private var lastActivity = ContinuousClock.now
    private(set) var asleep = false
    private(set) var scratched: ContinuousClock.Instant?
    private(set) var lag: CGSize = .zero
    private(set) var moved: ContinuousClock.Instant?

    private(set) var learned: ContinuousClock.Instant?

    func learnedWord() {
        wake()
        learned = lastActivity
    }

    func wake() {
        lastActivity = .now
        if asleep { asleep = false }
    }

    func dozeWhenQuiet() async {
        wake()
        while !Task.isCancelled {
            let bedtime = lastActivity + CompanionTiming.quiet.duration
            try? await Task.sleep(until: bedtime, clock: .continuous)
            guard !Task.isCancelled else { return }
            if ContinuousClock.now >= lastActivity + CompanionTiming.quiet.duration {
                asleep = true
                return
            }
        }
    }

    func dragged(to origin: CGPoint) {
        wake()
        lag = motion.inertia(x: origin.x, y: origin.y, at: lastActivity).size
        moved = lastActivity
    }

    func settle() { lag = .zero }

    func reset() {
        wake()
        scratched = nil
        learned = nil
        motion = CompanionMotion()
        lag = .zero
        pose = nil
    }

    func follow(_ phase: HoverPhase) {
        guard case .active(let point) = phase, let center else {
            reset()
            return
        }
        let dx = point.x - center.x
        let dy = point.y - center.y
        wake()
        let next = motion.follow(x: dx, y: dy, at: lastActivity)
        if next.scratched { scratched = lastActivity }
        pose = next
    }
}

extension CompanionMotion.Offset {
    var size: CGSize { CGSize(width: width, height: height) }
}
