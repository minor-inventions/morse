import Foundation
import Testing

@testable import MorseCore
@testable import MorseTurnTaking

// When a hands-free take ends.

@Suite struct DictationEndTests {
    /// Feeds 100 ms slices from `from` to `to`, all at one loudness; returns the first action.
    func feed(_ end: inout DictationEnd, loud: Bool, from: Double, to: Double) -> (DictationEnd.Action, Double)? {
        // Whole tenths, so the times add up exactly.
        for tenth in Int((from * 10).rounded()) + 1...Int((to * 10).rounded()) {
            let time = Double(tenth) / 10
            if let action = end.heard(loudness: loud ? 0.1 : 0.001, at: time) { return (action, time) }
        }
        return nil
    }

    @Test("Talk, then 2 s of quiet: it's over, 2 s after the last word")
    func pauseEnds() throws {
        var end = DictationEnd(started: 0)
        #expect(feed(&end, loud: true, from: 0, to: 3) == nil)
        let (action, at) = try #require(feed(&end, loud: false, from: 3, to: 6))
        #expect(action == .finish)
        #expect(abs(at - 5.0) < 0.05)
    }

    @Test("A thinking pause shorter than 2 s doesn't end it")
    func shortPauseContinues() throws {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 1)
        #expect(feed(&end, loud: false, from: 1, to: 2.9) == nil)  // 1.9 s of quiet
        #expect(feed(&end, loud: true, from: 2.9, to: 4) == nil)  // talking again
        let (action, at) = try #require(feed(&end, loud: false, from: 4, to: 7))
        #expect(action == .finish)
        #expect(abs(at - 6) < 0.05)
    }

    @Test("Saying nothing after the start gives up after 4 s, not 2")
    func nothingSaid() throws {
        var end = DictationEnd(started: 10)
        let (action, at) = try #require(feed(&end, loud: false, from: 10, to: 20))
        #expect(action == .finish)
        #expect(abs(at - 14) < 0.05)
    }

    @Test("A sound in the first moments isn't the user starting to talk")
    func phraseTail() throws {
        var end = DictationEnd(started: 0)
        #expect(feed(&end, loud: true, from: 0, to: 0.2) == nil)
        let (action, at) = try #require(feed(&end, loud: false, from: 0.2, to: 6))
        #expect(action == .finish)
        #expect(abs(at - 4) < 0.05)  // the 4 s rule, not the 2 s one
    }

    @Test("In a noisy room, a pause is quiet compared to the room, not to silence")
    func noisyRoom() throws {
        // The room hums at 0.03 RMS: above `Audio.quiet`, so with no background it would never pause.
        var end = DictationEnd(started: 0, background: 0.03)
        #expect(end.speaking == 0.06)
        for step in 1...20 { _ = end.heard(loudness: 0.2, at: Double(step) / 10) }
        var finished: Double?
        for step in 21...60 {
            if end.heard(loudness: 0.03, at: Double(step) / 10) == .finish { finished = Double(step) / 10; break }
        }
        #expect(finished.map { abs($0 - 4.0) < 0.05 } == true)
    }
}
