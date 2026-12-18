import Testing

@testable import MorseCore
@testable import MorseDictation

/// A take that ends with no answer says why in the log, with levels only.
@Suite("Unanswered takes") struct UnansweredTests {
    let rate = Audio.sampleRate

    @Test func measuresLevels() {
        let heard = TakeLevels([Float](repeating: 0.05, count: rate) + [Float](repeating: 0.001, count: rate * 3))
        #expect(abs(heard.seconds - 4) < 0.01)
        #expect(abs(heard.loudest - 0.05) < 0.0001)
        #expect(heard.slices == 40)
        #expect(heard.zeros == 0)
        #expect(!heard.digitalSilence)
    }

    @Test func zerosAreTheMic() {
        let heard = TakeLevels([Float](repeating: 0.05, count: rate / 10) + [Float](repeating: 0, count: rate * 3))
        #expect(heard.digitalSilence)
        #expect(Unanswered.reason(silence: false, levels: heard) == .micSilent)
    }

    @Test func reasons() {
        let quiet = TakeLevels([Float](repeating: 0.001, count: rate * 3))
        #expect(Unanswered.reason(silence: true, levels: quiet) == .silence)
        #expect(Unanswered.reason(silence: false, levels: quiet) == .noWords)
        #expect(Unanswered.reason(silence: false, levels: nil) == .noWords)
    }

    @Test func summaryHasNumbersOnly() {
        let summary = TakeLevels([Float](repeating: 0.02, count: rate)).summary
        #expect(summary == "1.0 s, loudest 0.0200, 0 of 10 slices zero")
    }
}
