import Foundation
import MorseText
import Testing

struct CompanionMotionTests {
    @Test func gazeWidensAtTheCenterAndEasesTowardThePointer() {
        var motion = CompanionMotion()
        let now = ContinuousClock.now
        let center = motion.follow(x: 0, y: 0, at: now)
        #expect(center.offset == .zero)
        #expect(center.openness == 1.24 && center.lean == 0)
        let near = motion.follow(x: -20, y: 12, at: now)
        #expect(near.lean < 0 && near.openness > 1)
        let far = motion.follow(x: 300, y: -400, at: now)
        #expect(far.offset.width > 1 && far.offset.width < 2)
        #expect(far.offset.height < -1 && far.offset.height > -2)
        #expect(far.lean == 0 && far.openness == 1)
    }

    @Test func scratchesNeedTwoRealTurnsInsideTheHead() {
        var motion = CompanionMotion()
        let now = ContinuousClock.now
        func stroke(x: Double, y: Double, at time: ContinuousClock.Instant) -> Bool {
            motion.follow(x: x, y: y, at: time).scratched
        }
        for x: Double in [-10, 0, 10, 9, 10, -8, -7] {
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
        #expect(motion.inertia(x: 0, y: 0, at: now) == .zero)
        let lag = motion.inertia(x: 100, y: 100, at: now + .milliseconds(16))
        #expect(lag.width < 0 && lag.height > 0)
        #expect(hypot(lag.width, lag.height) <= 2.6)
        #expect(motion.inertia(x: 0, y: 0, at: now + .seconds(1)) == .zero)
    }
}
