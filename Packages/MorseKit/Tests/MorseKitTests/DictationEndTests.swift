import Foundation
import Testing

@testable import MorseCore
@testable import MorseTurnTaking

// When a hands-free take ends.

@Suite struct DictationEndTests {
    /// Feeds 100 ms slices from `from` to `to`, all at one loudness; returns when it was over.
    func feed(_ end: inout DictationEnd, loud: Bool, from: Double, to: Double) -> Double? {
        // Whole tenths, so the times add up exactly.
        for tenth in Int((from * 10).rounded()) + 1...Int((to * 10).rounded()) {
            let time = Double(tenth) / 10
            if end.heard(loudness: loud ? 0.1 : 0.001, at: time) { return time }
        }
        return nil
    }

    @Test("Talk, then 2 s of quiet: it's over, 2 s after the last word")
    func pauseEnds() throws {
        var end = DictationEnd(started: 0)
        #expect(feed(&end, loud: true, from: 0, to: 3) == nil)
        let at = try #require(feed(&end, loud: false, from: 3, to: 6))
        #expect(abs(at - 5.0) < 0.05)
    }

    @Test("A thinking pause shorter than 2 s doesn't end it")
    func shortPauseContinues() throws {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 1)
        #expect(feed(&end, loud: false, from: 1, to: 2.9) == nil)  // 1.9 s of quiet
        #expect(feed(&end, loud: true, from: 2.9, to: 4) == nil)  // talking again
        let at = try #require(feed(&end, loud: false, from: 4, to: 7))
        #expect(abs(at - 6) < 0.05)
    }

    @Test("Saying nothing after the start gives up after 4 s, not 2")
    func nothingSaid() throws {
        var end = DictationEnd(started: 10)
        let at = try #require(feed(&end, loud: false, from: 10, to: 20))
        #expect(abs(at - 14) < 0.05)
    }

    @Test("A sound in the first moments isn't the user starting to talk")
    func phraseTail() throws {
        var end = DictationEnd(started: 0)
        #expect(feed(&end, loud: true, from: 0, to: 0.2) == nil)
        let at = try #require(feed(&end, loud: false, from: 0.2, to: 6))
        #expect(abs(at - 4) < 0.05)  // the 4 s rule, not the 2 s one
    }

    @Test("After the key, with the room unmeasured, a hum under 0.01 is still a pause, so the turn can end")
    func unmeasuredRoomKeepsTheOldFloor() throws {
        var end = DictationEnd(started: 0)
        #expect(end.speaking == Audio.quiet)
        _ = feed(&end, loud: true, from: 0, to: 1)
        // A fan at 0.006: no talking, so the 2 s pause ends it.
        var finished: Double?
        for tenth in 11...40 where finished == nil {
            if end.heard(loudness: 0.006, at: Double(tenth) / 10) { finished = Double(tenth) / 10 }
        }
        #expect(abs((finished ?? 0) - 3.0) < 0.05)
    }
}
