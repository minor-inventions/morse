import AVFoundation
import Foundation
import Testing

@testable import MorseAudio
@testable import MorseCore
@testable import MorseKeys
@testable import MorsePipeline
@testable import MorseSpeech
@testable import MorseWake

// The wake word (docs/adr/0018-wake-word.md, docs/adr/0020-wake-word-in-the-app.md):
// the ending rules, the text cut from a woken dictation, and the trigger. The listener
// and its buffer are in WakeListenerTests.swift.

// MARK: - Ending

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

    func pause(of action: DictationEnd.Action) -> Int? {
        if case .check(let pause, _) = action { pause } else { nil }
    }

    @Test("Talk, then 2 s of quiet: it's over, 2 s after the last word, and a sentence isn't checked for \"done\"")
    func pauseEnds() throws {
        var end = DictationEnd(started: 0)
        #expect(feed(&end, loud: true, from: 0, to: 3) == nil)
        // 2.7 s of speech in one breath: too long to be "done" alone, so no check.
        let (action, at) = try #require(feed(&end, loud: false, from: 3, to: 6))
        #expect(action == .finish)
        #expect(abs(at - 5.0) < 0.05)
    }

    @Test(
        "\"Done\" on its own after a gap, then a short pause, ends it without waiting the 2 s",
        arguments: ["done", "Done.", "done!"])
    func doneEnds(word: String) throws {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 2)  // "Send it to Bob."
        _ = feed(&end, loud: false, from: 2, to: 2.5)  // a breath
        _ = feed(&end, loud: true, from: 2.5, to: 2.9)  // "done"
        let (check, at) = try #require(feed(&end, loud: false, from: 2.9, to: 4))
        let pause = try #require(pause(of: check)); guard case .check(_, let seconds) = check else { return }
        #expect(abs(at - 3.6) < 0.05)
        // Only "done" is transcribed: the burst since the breath, with a margin.
        #expect(seconds > 1.0 && seconds < 1.4)
        #expect(end.said(word, pause: pause) == .finish)
    }

    @Test("\"The build is done\" said in one breath doesn't end it early; the 2 s pause does")
    func doneInASentence() throws {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 0.9)  // a short sentence: "build's done"
        let (check, _) = try #require(feed(&end, loud: false, from: 0.9, to: 2))
        let pause = try #require(pause(of: check))
        // The model hears the whole burst, not only "done": it doesn't end.
        #expect(end.said("Build's done.", pause: pause) == nil)
        let (action, at) = try #require(feed(&end, loud: false, from: 1.6, to: 4))
        #expect(action == .finish)
        #expect(abs(at - 2.9) < 0.05)
    }

    @Test("A thinking pause shorter than 2 s doesn't end it, and a late answer about it is ignored")
    func shortPauseContinues() throws {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 1)
        let (check, _) = try #require(feed(&end, loud: false, from: 1, to: 2.5))
        #expect(pause(of: check) == 1)
        #expect(feed(&end, loud: false, from: 1.8, to: 2.9) == nil)  // 1.9 s of quiet
        #expect(feed(&end, loud: true, from: 2.9, to: 4) == nil)  // talking again
        // "done" said before the pause: the answer comes too late to count.
        #expect(end.said("done", pause: 1) == nil)
        let (next, _) = try #require(feed(&end, loud: false, from: 4, to: 5))
        #expect(pause(of: next) == 2)
    }

    @Test("Saying nothing after the phrase gives up after 4 s, not 2")
    func nothingSaid() throws {
        var end = DictationEnd(started: 10)
        let (action, at) = try #require(feed(&end, loud: false, from: 10, to: 20))
        #expect(action == .finish)
        #expect(abs(at - 14) < 0.05)
    }

    @Test("The phrase's own tail, replayed at the start, isn't the user starting to talk")
    func phraseTail() throws {
        var end = DictationEnd(started: 0)
        #expect(feed(&end, loud: true, from: 0, to: 0.2) == nil)  // "…vis" from the replay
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

// MARK: - Text

@Suite struct SpokenEdgesTests {
    let edges = SpokenEdges(phrase: ["hey", "morse"], endWord: SpokenEdges.done)

    @Test(
        "What's left of the phrase is cut from the start, and \"done\" from the end",
        arguments: [
            ("Morse, open the file.", "Open the file."),
            ("Hey Morse open the file", "Open the file"),
            ("open the file", "open the file"),
            ("Send it to Bob, done.", "Send it to Bob."),
            ("Send it to Bob done.", "Send it to Bob."),
            ("Send it to Bob. Done.", "Send it to Bob."),
            ("Morse, send it, done.", "Send it."),
            ("Done.", ""),
            ("Morse.", ""),
            // Only the phrase's own end counts: "hey" alone is a word people start with.
            ("Hey, what's the plan?", "Hey, what's the plan?"),
            ("The job is done now.", "The job is done now."),
            ("I'm done", "I'm"),
            // The clip starts before the phrase: a word said before it goes with it.
            ("so hey Morse, open the file", "Open the file"),
            ("Hey, Morse, open the file.", "Open the file."),
            // Misheard by a letter or two, right after "hey".
            ("Hey Moss, open the file.", "Open the file."),
            ("Hey Mores open the file", "Open the file"),
            // Not after "hey", and not near the start: left alone.
            ("Open the file and tell Morris", "Open the file and tell Morris"),
            ("Tell them the Morse code story", "Tell them the Morse code story"),
        ])
    func cuts(said: String, pasted: String) {
        #expect(edges.apply(to: said) == pasted)
    }

    @Test("After the key ended it, a closing \"done\" was meant and stays")
    func keyEnded() {
        let edges = SpokenEdges(phrase: ["hey", "morse"])
        #expect(edges.apply(to: "Morse, mark it as done.") == "Mark it as done.")
    }

    @Test("Text with nothing to cut comes back exactly as it was")
    func untouched() {
        let text = "3 + 4  =  7 — right?"
        #expect(edges.apply(to: text) == text)
    }

    @Test("The pipeline cuts the edges before spelling, rules and cleanup")
    func pipeline() async throws {
        let speech = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }
        let pipeline = Pipeline(speech: Reply("Morse, run just check, done."))
        let result = try await pipeline.run(speech, context: Context(), mode: .dictate, edges: edges)
        #expect(result.outcome == .paste("Run just check."))
    }
}

private struct Reply: SpeechToText {
    let name = "Fake"
    let text: String
    init(_ text: String) { self.text = text }
    func transcribe(_ samples: [Float]) async throws -> String { text }
}

// MARK: - Trigger

@Suite struct WakeTriggerTests {
    @Test("The wake word starts hands-free listening; a pause, the key or the pill ends it")
    func wake() {
        for end: Trigger.Event in [.ended, .click] {
            var trigger = Trigger(.oneKey(lone: false))
            #expect(trigger.handle(.wake, at: 0) == [.listen])
            #expect(trigger.isHandsFree)
            #expect(trigger.handle(end, at: 3) == [.finish])
            #expect(trigger.state == .idle)
        }
        var trigger = Trigger(.oneKey(lone: false))
        _ = trigger.handle(.wake, at: 0)
        #expect(trigger.handle(.down(.main), at: 2) == [])
        #expect(trigger.handle(.up(.main), at: 2.1) == [.finish])
    }

    @Test("A wake while already listening does nothing; Esc still throws the audio away")
    func wakeWhileListening() {
        var held = Trigger(.oneKey(lone: false))
        _ = held.handle(.down(.main), at: 0)
        #expect(held.handle(.wake, at: 0.1) == [])
        #expect(held.handle(.tick, at: 0.5) == [])
        #expect(held.handle(.ended, at: 0.6) == [])  // only the key ends a hold
        #expect(held.isListening)
        var tapped = Trigger(.oneKey(lone: false))
        _ = tapped.handle(.down(.main), at: 0)
        _ = tapped.handle(.up(.main), at: 0.1)
        #expect(tapped.handle(.wake, at: 1) == [])
        #expect(tapped.isHandsFree)
        var woken = Trigger(.oneKey(lone: false))
        _ = woken.handle(.wake, at: 0)
        #expect(woken.handle(.escape, at: 1) == [.discard])
    }
}
