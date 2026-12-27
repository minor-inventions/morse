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

    @Test("A color holds while the glass closes and is there at once when it opens again")
    func color() {
        let light = PillLight()
        let working = light.tone(PillMood(.assistant(.working("Sending"))))
        #expect(working.finished == 0 && working.fresh)
        let ended = light.tone(done)
        #expect(ended.finished == 1 && !ended.fresh)
        let closing = light.tone(PillMood(.resting))
        #expect(closing.finished == 1 && !closing.fresh)
        let reopened = light.tone(PillMood(.offer))
        #expect(reopened.finished == 0 && reopened.fresh)
    }

    @Test("A sudden sound swells the light by the phrase, and a pause in hearing isn't time passed")
    func voice() {
        let light = PillLight()
        light.hear(0, at: start)
        let first = light.hear(1, at: start + PillLight.sample)
        #expect(first > 0 && first < 0.06)
        for sample in 2...60 { light.hear(1, at: start + Double(sample) * PillLight.sample) }
        #expect(light.voice > 0.98)
        light.hear(0, at: start + 3600)
        #expect(light.voice > 0.8)
    }

    @Test("Silence brings the light to rest, so nothing goes on redrawing it")
    func rest() {
        let light = PillLight()
        for sample in 0...100 { light.hear(1, at: start + Double(sample) * PillLight.sample) }
        var last = light.voice
        var sample = 100
        while sample < 500 {
            sample += 1
            let now = light.hear(0, at: start + Double(sample) * PillLight.sample)
            // No step may jump: that reads as a flicker.
            #expect(now <= last && last - now < 0.1)
            last = now
        }
        #expect(last == 0)
    }
}
