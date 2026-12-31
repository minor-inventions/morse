import Foundation
import MorseShell
import MorseText
import Testing

struct CompanionPlayTests {
    @Test func signalsUseMorseTiming() {
        func pulses(_ signal: CompanionSignal) -> [Int] {
            signal.units.split(separator: false).map(\.count)
        }
        #expect(pulses(.hi) == [1, 1, 1, 1, 1, 1])
        #expect(pulses(.ok) == [3, 3, 3, 3, 1, 3])
        #expect(pulses(.m) == [3, 3])
        #expect(CompanionSignal.hi.units.split(separator: true).map(\.count) == [1, 1, 1, 3, 1])
    }

    @Test(arguments: [30.0, 60, 120])
    func bounceStaysInsideAndComesToRest(rate: Double) {
        var play = CompanionPlay()
        let r = CompanionPlay.radius
        let size = CompanionPlay.size
        play.place(CGPoint(x: -1, y: 1000))
        #expect(play.dot == CGPoint(x: r, y: size.height - r))
        play.toss(CGSize(width: 2000, height: -3000))
        var bounced = false
        for _ in 0..<Int(rate * 8) {
            let moving = play.advance(seconds: 1 / rate)
            bounced = bounced || play.velocity.width < 0
            #expect((r...size.width - r).contains(play.dot.x))
            #expect((r...size.height - r).contains(play.dot.y))
            if !moving { break }
        }
        #expect(bounced)
        #expect(play.velocity == .zero)
        #expect(play.dot.y == size.height - r)
    }
}
