import Foundation
import MorseShell
import Testing

struct CompanionMotionTests {
    @Test func scratchesNeedTwoRealTurnsInsideTheHead() {
        var motion = CompanionMotion()
        let now = ContinuousClock.now
        func stroke(x: CGFloat, y: CGFloat, at time: ContinuousClock.Instant) -> Bool {
            motion.stroke(x: x, y: y, at: time)
        }
        for x: CGFloat in [-10, 0, 10, 9, 10, -8, -7] {
            #expect(!stroke(x: x, y: 0, at: now))
        }
        #expect(stroke(x: 8, y: 0, at: now))
        #expect(!stroke(x: 0, y: 15, at: now))
        #expect(!stroke(x: 8, y: 0, at: now))
        #expect(!stroke(x: -8, y: 0, at: now))
        #expect(!stroke(x: 8, y: 0, at: now + .seconds(1)))
    }

    @Test func eyesLagBehindTheWindowAndStayInsideTheHead() {
        var motion = CompanionMotion()
        let now = ContinuousClock.now
        #expect(motion.inertia(origin: .zero, at: now) == .zero)
        let lag = motion.inertia(origin: CGPoint(x: 100, y: 100), at: now + .milliseconds(16))
        #expect(lag.width < 0 && lag.height > 0)
        #expect(hypot(lag.width, lag.height) <= 2.6)
        #expect(motion.inertia(origin: .zero, at: now + .seconds(1)) == .zero)
    }
}
