import Foundation
import Testing

@testable import MorseShell

@Suite("Morse's light: its color, and how it follows a voice")
@MainActor struct PillLightTests {
    private let done = PillMood(.assistant(.ended(.done, "Sent")))
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test("Only a finished task is green and only a problem is amber")
    func meaning() {
        for face: NotchFace in [
            .assistant(.ended(.done, "Sent")), .chat(.assistant(.ended(.done, "Sent"))),
        ] {
            #expect(PillMood(face).finished == 1 && PillMood(face).trouble == 0)
        }
        for face: NotchFace in [
            .problem(.noSound), .chat(.problem(.noSound)), .assistant(.ended(.failed, "No")),
            .chat(.assistant(.ended(.failed, "No"))),
        ] {
            #expect(PillMood(face).trouble == 1 && PillMood(face).finished == 0)
        }
        for face: NotchFace in [
            .offer, .listening, .working, .pasted, .copied("Hi", revision: false), .chat(.chat(.ready)),
            .assistant(.ended(.stopped, "Stopped")),
        ] {
            #expect(PillMood(face).finished + PillMood(face).trouble == 0)
        }
    }

    @Test("A color arrives over its turn, holds while the glass closes and is gone before it opens again")
    func color() {
        let light = PillLight()
        light.sound = 0
        light.advance(to: start)
        #expect(light.color(PillMood(.assistant(.working("Sending"))), lit: 1, still: false).finished == 0)
        var frame = 0, before = 0.0
        while frame < 30 {
            frame += 1
            light.sound = 0
            light.advance(to: start + Double(frame) / 30)
            let now = light.color(done, lit: 1, still: false).finished
            // No frame may jump: that reads as a flash.
            #expect(now >= before && now - before < 0.06)
            before = now
        }
        #expect(before == 1)
        #expect(light.color(PillMood(.resting), lit: 0.5, still: false).finished == 1)
        #expect(light.color(PillMood(.resting), lit: 0.01, still: false).finished == 0)
        #expect(light.color(PillMood(.offer), lit: 0.1, still: false).finished == 0)
    }

    @Test("Reduce Motion shows the color at once")
    func still() {
        #expect(PillLight().color(done, lit: 1, still: true).finished == 1)
    }

    @Test("A sudden sound swells the light, and a pause in drawing isn't time passed")
    func voice() {
        let light = PillLight()
        light.sound = 0
        light.advance(to: start)
        light.sound = 1
        light.advance(to: start + 1.0 / 30)
        #expect(light.voice > 0 && light.voice < 0.05)
        for frame in 2...60 { light.advance(to: start + Double(frame) / 30) }
        #expect(light.voice > 0.98)
        let time = light.time
        light.sound = 0
        light.advance(to: start + 3600)
        #expect(light.time - time <= 0.1 + 1e-9)
        light.sound = 0
        light.advance(to: start + 3600)
        #expect(light.time - time <= 0.1 + 1e-9)
    }
}
