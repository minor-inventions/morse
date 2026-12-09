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
// the ending rules, the rolling buffer, the hand-over to the recorder, and that no audio
// is kept. None of these open the microphone: a fake mic hands over chunks the test makes.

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

    @Test("Talk, then 2 s of quiet: it's over, 2 s after the last word")
    func pauseEnds() throws {
        var end = DictationEnd(started: 0)
        #expect(feed(&end, loud: true, from: 0, to: 3) == nil)
        let (check, _) = try #require(feed(&end, loud: false, from: 3, to: 3.75))
        #expect(check == .checkLastWord(pause: 1))
        // The last word wasn't "done": it keeps listening until the 2 s are up.
        #expect(end.lastWord("file.", pause: 1) == nil)
        let (action, at) = try #require(feed(&end, loud: false, from: 3.7, to: 6))
        #expect(action == .finish)
        #expect(abs(at - 5.0) < 0.05)
    }

    @Test("\"Done\" then a short pause ends it without waiting the 2 s", arguments: ["done", "Done.", "done!"])
    func doneEnds(word: String) throws {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 2)
        let (check, at) = try #require(feed(&end, loud: false, from: 2, to: 3))
        #expect(check == .checkLastWord(pause: 1))
        #expect(abs(at - 2.7) < 0.05)
        #expect(end.lastWord(word, pause: 1) == .finish)
    }

    @Test("A thinking pause shorter than 2 s doesn't end it, and a late answer about it is ignored")
    func shortPauseContinues() throws {
        var end = DictationEnd(started: 0)
        _ = feed(&end, loud: true, from: 0, to: 1)
        let (check, _) = try #require(feed(&end, loud: false, from: 1, to: 2.5))
        #expect(check == .checkLastWord(pause: 1))
        #expect(feed(&end, loud: false, from: 1.8, to: 2.9) == nil)  // 1.9 s of quiet
        #expect(feed(&end, loud: true, from: 2.9, to: 4) == nil)  // talking again
        // "done" said mid-sentence, before the pause: the answer comes too late to count.
        #expect(end.lastWord("done", pause: 1) == nil)
        let (next, _) = try #require(feed(&end, loud: false, from: 4, to: 5))
        #expect(next == .checkLastWord(pause: 2))
    }

    @Test("Saying nothing after the phrase gives up after 4 s, not 2")
    func nothingSaid() throws {
        var end = DictationEnd(started: 10)
        let (action, at) = try #require(feed(&end, loud: false, from: 10, to: 20))
        #expect(action == .finish)
        #expect(abs(at - 14) < 0.05)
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

// MARK: - Buffer and listener

@Suite struct RollingBufferTests {
    @Test("Holds the last 2 s at most (plus one chunk), oldest dropped first")
    func bounded() {
        var buffer = RollingBuffer<Int>(keep: 2)
        for index in 0..<100 { buffer.append(index, end: UInt64(index + 1), seconds: 0.1) }
        #expect(buffer.seconds <= 2.1 + 1e-9)
        #expect(buffer.entries.map(\.chunk) == Array(80..<100))
        #expect(buffer.since(95).map(\.chunk) == [95, 96, 97, 98, 99])
        buffer.clear()
        #expect(buffer.entries.isEmpty && buffer.seconds == 0)
    }
}

/// A microphone the test speaks into: `say` hands over 100 ms of 48 kHz audio.
private final class FakeMic: AudioSource, @unchecked Sendable {
    // @unchecked: tests call `say` from one thread, after `start` returns.
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    private var deliver: (@Sendable (AVAudioPCMBuffer, UInt64) -> Void)?
    private(set) var opened = 0
    private(set) var time: UInt64 = 1_000

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        opened += 1
        self.deliver = deliver
        return format
    }

    func stop() { deliver = nil }

    /// 100 ms at `level` (a tone; 0 is silence). Returns the chunk's end time.
    @discardableResult
    func say(_ level: Float) -> UInt64 {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        buffer.frameLength = 4800
        for index in 0..<4800 { buffer.floatChannelData![0][index] = level * Float(sin(Double(index) / 7)) }
        time += 100
        deliver?(buffer, time)
        return time
    }
}

/// Wakes on any 16 kHz audio louder than 0.3; counts what it was fed.
private final class LoudDetector: WakeDetector, @unchecked Sendable {
    // @unchecked: called only on the listener's queue; tests read after `drain`.
    private(set) var fed = 0
    private(set) var resets = 0
    func score(_ samples: [Float]) throws -> Float {
        fed += samples.count
        return Audio.loudness(samples) > 0.3 ? 1 : 0
    }
    func reset() { resets += 1 }
}

private final class Wakes: @unchecked Sendable {
    // @unchecked: guarded by `lock`.
    private let lock = NSLock()
    private var all: [Wake] = []
    func add(_ wake: Wake) { lock.withLock { all.append(wake) } }
    var list: [Wake] { lock.withLock { all } }
}

@Suite private struct WakeListenerTests {
    let mic = FakeMic()
    let detector = LoudDetector()
    let wakes = Wakes()
    let listener: WakeListener

    init() throws {
        let mic = mic
        let wakes = wakes
        listener = WakeListener(detector: detector, threshold: 0.5, mic: { mic }, onWake: { wakes.add($0) })
        try listener.start()
    }

    /// Waits for the listener's detection queue to catch up.
    func drain() async { try? await Task.sleep(for: .milliseconds(150)) }

    @Test("Before the phrase, only the last 2 s are held, in memory; stopping forgets them")
    func noAudioKept() async {
        for _ in 0..<100 { mic.say(0.01) }  // 10 s of a quiet room
        #expect(listener.heldSeconds <= WakeListener.keep + 0.1 + 1e-9)
        #expect(listener.heldSeconds >= WakeListener.keep - 1e-9)
        listener.stop()
        #expect(listener.heldSeconds == 0)
        #expect(!listener.isListening)
        mic.say(0.5)  // late audio after stop: ignored
        await drain()
        #expect(listener.heldSeconds == 0)
        #expect(wakes.list.isEmpty)
    }

    @Test("The phrase wakes it once, with the room's level before it; it then rests until resumed")
    func wakesOnce() async throws {
        for _ in 0..<10 { mic.say(0.02) }
        let at = mic.say(0.5)
        mic.say(0.5)
        await drain()
        let wake = try #require(wakes.list.first)
        #expect(wakes.list.count == 1)
        #expect(wake.at == at)
        #expect(abs(wake.background - Float(0.02 / 2.0.squareRoot())) < 0.003)  // a sine's RMS
        listener.resume()
        mic.say(0.5)
        await drain()
        #expect(wakes.list.count == 2)
    }

    @Test("The recorder gets the audio from just before the phrase, then live audio, from the same mic")
    func handOver() async throws {
        for _ in 0..<5 { mic.say(0.02) }
        let before = mic.say(0.02)  // the moment the recording should start after
        let phrase = mic.say(0.5)
        await drain()
        #expect(wakes.list.first?.at == phrase)

        let recorder = Recorder(mic: { fatalError("the recorder must not open a mic of its own") })
        try recorder.start(from: listener.handOff(from: before))
        for _ in 0..<5 { mic.say(0.1) }  // the dictation
        let heard = recorder.stop()
        // 100 ms of the phrase, replayed, then 500 ms live: 16 kHz.
        #expect(abs(heard.count - 9_600) <= 64)
        #expect(Audio.loudness(Array(heard[200..<1400])) > 0.3)
        #expect(mic.opened == 1)

        // While it records, the detector rests; after, the buffer is empty and listening starts afresh.
        let fedBefore = detector.fed
        #expect(listener.heldSeconds == 0)
        await drain()
        #expect(detector.fed == fedBefore)
        #expect(detector.resets >= 1)
        mic.say(0.5)
        await drain()
        #expect(wakes.list.count == 2)
    }

    @Test("Turned off mid-dictation: the dictation keeps its audio, then the mic closes and nothing is held")
    func stopDuringDictation() async throws {
        let now = mic.say(0.02)
        let recorder = Recorder(mic: { fatalError("the recorder must not open a mic of its own") })
        try recorder.start(from: listener.handOff(from: now))
        mic.say(0.1)
        listener.stop()
        #expect(!listener.isListening)
        mic.say(0.1)  // the dictation still hears this
        #expect(abs(recorder.stop().count - 3_200) <= 64)
        #expect(listener.heldSeconds == 0)
        mic.say(0.5)  // the mic is closed: nothing arrives, nothing wakes
        await drain()
        #expect(listener.heldSeconds == 0)
        #expect(wakes.list.isEmpty)
    }

    @Test("Stopping while the mic is handing over a chunk doesn't hang")
    func stopWhileDelivering() async throws {
        // A real mic: stopping waits for the chunk being delivered, which takes the listener's lock.
        let listener = WakeListener(
            detector: LoudDetector(), threshold: 0.5, mic: { PlayedAudio([Float](repeating: 0.01, count: 48_000)) },
            onWake: { _ in })
        try listener.start()
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(37))
            listener.stop()
            try listener.start()
        }
        listener.stop()
        #expect(!listener.isListening)
    }

    @Test("A dictation started by the key replays nothing from before it")
    func keyDictation() throws {
        for _ in 0..<10 { mic.say(0.2) }
        let now = mic.say(0.02)
        let recorder = Recorder(mic: { fatalError("the recorder must not open a mic of its own") })
        try recorder.start(from: listener.handOff(from: now))
        mic.say(0.1)
        #expect(abs(recorder.stop().count - 1_600) <= 64)
    }
}

@Suite struct BundledWakeModelTests {
    @Test("The bundled model loads from the app's own files and stays quiet on silence and a hum")
    func loads() throws {
        let model = WakeModel.bundled
        #expect(model.url.isFileURL)
        #expect(model.shown == "Hey Jarvis")
        let detector = try LiveKitDetector(model)
        let silence = [Float](repeating: 0, count: 16_000 * 3)
        let hum = (0..<16_000 * 3).map { Float(sin(Double($0) / 20)) * 0.05 }
        #expect(try detector.wakes(in: silence, threshold: model.threshold).isEmpty)
        #expect(try detector.wakes(in: hum, threshold: model.threshold).isEmpty)
    }
}
