import Foundation
import MorseShell
import Testing

@Suite("The glass between the pill and chat")
struct ChatRevealTests {
    private let card = CGSize(width: 400, height: 424)

    @Test(
        "Starts at the drawn size, including halfway through hover",
        arguments: [
            CGSize(width: 27, height: 16), CGSize(width: 75, height: 24), CGSize(width: 118, height: 30),
        ])
    func endpoints(pill: CGSize) {
        let start = ChatReveal(progress: 0)
        #expect(start.size(from: pill, to: card) == pill)
        #expect(start.radius(height: pill.height, resting: 26) == pill.height / 2)
        #expect(start.pillOpacity == 1)
        #expect(start.tint == 0 && start.shadow == 0)
        let end = ChatReveal(progress: 1)
        #expect(end.size(from: pill, to: card) == card)
        #expect(end.radius(height: card.height, resting: 26) == 26)
        #expect(end.nearOpacity == 1 && end.farOpacity == 1)
        #expect(end.tint == 1 && end.shadow == 1)
    }

    @Test("The sides lead and the field resolves before the older words")
    func opening() {
        let half = ChatReveal(progress: 0.5)
        let size = half.size(from: CGSize(width: 118, height: 30), to: card)
        #expect(size.width > 300 && size.height < 200)
        #expect(half.pillOpacity == 0 && half.nearOpacity == 0)
        let reading = ChatReveal(progress: 0.8)
        #expect(reading.nearOpacity > 0.5 && reading.farOpacity == 0)
        #expect(reading.tint > 0.9)
    }

    @Test("Interrupted springs stay within the panel, with or without the composer")
    func overshoot() {
        let pill = CGSize(width: 27, height: 16)
        for height: CGFloat in [360, 424] {
            let target = CGSize(width: 400, height: height)
            #expect(ChatReveal(progress: -0.1).size(from: pill, to: target) == pill)
            let bounce = ChatReveal(progress: 1.15)
            let size = bounce.size(from: pill, to: target)
            #expect(size.height > height && size.height < height + 9)
            #expect(size.width > 400 && size.width < 402)
            #expect(bounce.tint == 1 && bounce.shadow == 1)
        }
    }
}
