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
