import MorseShell
import SwiftUI

/// The window supplies local hover events. Only the companion observes this state.
/// Keep a bounded direction, never a trail of pointer locations.
@MainActor @Observable final class SidebarGaze {
    nonisolated static let space = "Morse sidebar"
    @ObservationIgnored var center: CGPoint?
    private(set) var pose: Pose?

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
            let bedtime = lastActivity + .seconds(30)
            try? await Task.sleep(until: bedtime, clock: .continuous)
            guard !Task.isCancelled else { return }
            if ContinuousClock.now >= lastActivity + .seconds(30) {
                asleep = true
                return
            }
        }
    }

    func dragged(to origin: CGPoint) {
        wake()
        lag = motion.inertia(origin: origin, at: lastActivity)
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

    struct Pose: Equatable {
        let offset: CGSize
        let openness: CGFloat
        let lean: CGFloat
    }

    func follow(_ phase: HoverPhase) {
        guard case .active(let point) = phase, let center else {
            reset()
            return
        }
        let dx = point.x - center.x
        let dy = point.y - center.y
        wake()
        if motion.stroke(x: dx, y: dy, at: lastActivity) { scratched = lastActivity }
        let distance = hypot(dx, dy)
        // Ease through the middle instead of flipping at the tip of the pointer.
        // Looking right at the companion opens its eyes a little wider.
        let reach = hypot(distance, 64)
        pose = Pose(
            offset: CGSize(width: 2.8 * dx / reach, height: 2 * dy / reach),
            openness: 1 + 0.24 * max(0, 1 - distance / 32),
            lean: max(0, 1 - distance / 90) * dx / hypot(20, dx))
    }
}
