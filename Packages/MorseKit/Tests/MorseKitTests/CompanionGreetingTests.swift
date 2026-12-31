import MorseText
import Testing

struct CompanionGreetingTests {
    @Test func reactionTiming() {
        #expect(CompanionTiming.quiet.duration == .seconds(30))
        #expect(CompanionTiming.hold.duration == .milliseconds(240))
        #expect(CompanionTiming.scratch.duration == .milliseconds(850))
        #expect(CompanionTiming.glance.duration == .milliseconds(160))
        #expect(CompanionTiming.nod.duration == .milliseconds(120))
        #expect(CompanionTiming.dizzy.seconds == 1.25)
        #expect(CompanionTiming.signalUnit.duration == .milliseconds(145))
        #expect(CompanionTiming.wink.seconds == 0.74)
    }

    @Test func extraClicksDoNotRestartTheWobble() {
        var greeting = CompanionGreeting()
        func click(active: Bool) -> Bool { greeting.click(active: active) }
        #expect(click(active: false))
        #expect(!click(active: true))
        #expect(!greeting.dizzy)
        #expect(click(active: true))
        #expect(greeting.dizzy)
        #expect(!click(active: true))
        #expect(greeting.dizzy)
        #expect(click(active: false))
        #expect(!greeting.dizzy)
        for _ in 3...6 {
            _ = click(active: false)
            #expect(!greeting.mirrored)
        }
        _ = click(active: false)
        #expect(greeting.mirrored)
        _ = click(active: false)
        #expect(!greeting.mirrored)
    }
}
