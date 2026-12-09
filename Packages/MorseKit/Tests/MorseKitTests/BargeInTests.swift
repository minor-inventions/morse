import Testing

@testable import MorseCore
@testable import MorseWake

/// Talking over an answer with headphones on (ADR 0040): duck, judge, resume.
@Suite struct BargeInTests {
    @Test("300 ms of speech ducks the voice, and 600 ms asks for the words")
    func ducksThenJudges() {
        var rules = BargeIn()
        #expect(rules.heard(loudness: 0.2, at: 1.00) == nil)
        #expect(rules.heard(loudness: 0.2, at: 1.10) == nil)
        #expect(rules.heard(loudness: 0.2, at: 1.25) == .duck(since: 0.95))
        #expect(rules.isDucked)
        #expect(rules.heard(loudness: 0.2, at: 1.40) == nil)
        #expect(rules.heard(loudness: 0.2, at: 1.55) == .judge(since: 0.95))
        #expect(rules.heard(loudness: 0.2, at: 1.60) == nil)  // judged once
    }

    @Test("A cough doesn't duck; quiet for 1.5 s after ducking brings the voice back")
    func resumes() {
        var rules = BargeIn()
        #expect(rules.heard(loudness: 0.2, at: 1.0) == nil)
        #expect(rules.heard(loudness: 0.001, at: 1.05) == nil)
        #expect(!rules.isDucked)
        for t in stride(from: 2.0, through: 2.3, by: 0.05) { _ = rules.heard(loudness: 0.2, at: t) }
        #expect(rules.isDucked)
        #expect(rules.heard(loudness: 0.001, at: 3.0) != .resume)
        #expect(rules.heard(loudness: 0.001, at: 3.8) == .resume)
        #expect(!rules.isDucked)
    }

    @Test("Someone much quieter than the user doesn't count")
    func quieter() {
        var rules = BargeIn(userLevel: 0.4)
        for t in stride(from: 0.05, through: 2, by: 0.05) { #expect(rules.heard(loudness: 0.05, at: t) == nil) }
    }

    @Test("On speakers with the canceller, a wake needs 0.8")
    func threshold() {
        #expect(SelfWake.whilePlaying == 0.8)
        #expect(SelfWake.whilePlaying > WakeModel.bundled.threshold)
    }
}

/// Dip first on speakers (ADR 0040, Savi 2026-12-09).
@Suite struct SpeakerBargeInTests {
    let playing = ["The meeting moved to Thursday at three.", "Want me to add it to your calendar?"]

    @Test("Behind the on-Mac canceller: the room's rule from the first slice, down to 0.004 (ADR 0044)")
    func afterModel() {
        #expect(BargeIn.afterModel(background: 0).speaking == 0.004)
        #expect(BargeIn.afterModel(background: 0.01).speaking == 0.02)
        // The user's usual level isn't used: the model lowers it while Morse talks.
        #expect(BargeIn.afterModel(background: 0.001).speaking < BargeIn(userLevel: 0.13).speaking)
    }

    @Test func wordsForMorseStopIt() {
        #expect(BargeIn.verdict("Wait, which room is it in?", playing: playing) == .question)
    }

    @Test func closersStopAndWait() {
        #expect(BargeIn.verdict("Stop.", playing: playing) == .closer)
        #expect(BargeIn.verdict("never mind", playing: playing) == .closer)
    }

    @Test func backchannelsAndNothingGoOn() {
        #expect(BargeIn.verdict("Mm-hmm.", playing: playing) == .backchannel)
        #expect(BargeIn.verdict("", playing: playing) == .backchannel)
    }

    @Test func morsesOwnWordsHeardBackGoOn() {
        #expect(BargeIn.verdict("moved to Thursday at three", playing: playing) == .echo)
        #expect(BargeIn.verdict("add it to your calendar", playing: playing) == .echo)
        // Headphones pass nothing playing: never echo.
        #expect(BargeIn.verdict("add it to your calendar", playing: []) == .question)
    }

    @Test func echoFloorIsTheMedian() {
        #expect(BargeIn.echo([]) == 0)
        #expect(BargeIn.echo([0.01, 0.2, 0.012, 0.011, 0.013]) == 0.012)
        // The gate starts at twice the echo.
        #expect(BargeIn(background: BargeIn.echo([0.02, 0.02, 0.02])).speaking == 0.04)
    }

    @Test func countsReadAsOneLine() {
        var count = BargeInCount()
        count.dips = 3
        count.resumes = 2
        count.stops = 1
        #expect(count.summary == "3 dips, 1 stops, 0 closers, 2 resumes, 0 backchannels, 0 echoes")
    }
}
