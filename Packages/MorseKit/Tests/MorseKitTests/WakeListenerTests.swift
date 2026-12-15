import AVFoundation
import Foundation
import Testing

@testable import MorseAudio
@testable import MorseCore
@testable import MorseWake

// The wake word's listener (docs/adr/0020-wake-word-in-the-app.md): the rolling buffer,
// the hand-over to the recorder, and that no audio is kept. None of these open the
// microphone: a fake mic hands over chunks the test makes.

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

/// A shared engine that is slow to stop, like voice processing: `onStop` runs while it stops.
private final class SlowEngine: AudioSource, @unchecked Sendable {
    // @unchecked: used from the test's thread only.
    let mic = FakeMic()
    var onStop: () -> Void = {}
    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        try mic.start(deliver)
    }
    func stop() {
        onStop()
        mic.stop()
    }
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

    /// Each fake chunk enqueues detection before say() returns. Wait for exactly that work.
    /// Sleeping can let the real watchdog reopen the idle fake mic and erase the buffer.
    func drain() { listener.queue.sync {} }

    @Test("Before the phrase, only the last 3 s are held, in memory; stopping forgets them")
    func noAudioKept() {
        for _ in 0..<100 { mic.say(0.01) }  // 10 s of a quiet room
        #expect(listener.heldSeconds <= WakeListener.keep + 0.1 + 1e-9)
        #expect(listener.heldSeconds >= WakeListener.keep - 1e-9)
        listener.stop()
        #expect(listener.heldSeconds == 0)
        #expect(!listener.isListening)
        mic.say(0.5)  // late audio after stop: ignored
        drain()
        #expect(listener.heldSeconds == 0)
        #expect(wakes.list.isEmpty)
    }

    @Test("The phrase wakes it once, with the room's level before it; it then rests until resumed")
    func wakesOnce() throws {
        for _ in 0..<10 { mic.say(0.02) }
        let at = mic.say(0.5)
        mic.say(0.5)
        drain()
        let wake = try #require(wakes.list.first)
        #expect(wakes.list.count == 1)
        #expect(wake.at == at)
        #expect(abs(wake.background - Float(0.02 / 2.0.squareRoot())) < 0.003)  // a sine's RMS
        listener.resume()
        mic.say(0.5)
        drain()
        #expect(wakes.list.count == 2)
    }

    @Test("A conversation's mic takes over and gives back; the old one is closed, nothing held carries over")
    func switchesMic() {
        for _ in 0..<5 { mic.say(0.02) }
        let other = FakeMic()
        #expect(listener.use(other))
        #expect(listener.heldSeconds == 0)
        mic.say(0.5)  // the old mic is closed: not heard
        for _ in 0..<5 { other.say(0.05) }
        drain()
        #expect(wakes.list.isEmpty)
        #expect(abs(listener.loudness(last: 0.2) - Float(0.05 / 2.0.squareRoot())) < 0.005)
        #expect(!listener.use(other))  // already in use
        #expect(listener.use(nil))
        #expect(mic.opened == 2)
        other.say(0.5)  // closed now
        drain()
        #expect(wakes.list.isEmpty)
    }

    @Test("Handing the mic back: the watchdog firing mid-swap opens nothing, and the usual mic is live at once")
    func handBackIsLive() {
        let engine = SlowEngine()
        #expect(listener.use(engine))
        var checkedMidSwap = false
        let listener = listener
        engine.onStop = {
            listener.checkMic()  // the watchdog's tick, while the engine is still stopping
            checkedMidSwap = true
        }
        #expect(listener.use(nil))
        #expect(checkedMidSwap)
        #expect(mic.opened == 2)  // opened once by `start`, once by the hand-back: not by the watchdog
        #expect(listener.isListening)
        for _ in 0..<10 { mic.say(0.02) }
        let at = mic.say(0.5)
        mic.say(0.5)
        drain()
        #expect(wakes.list.count == 1)
        #expect(wakes.list.first.map { $0.at >= at } == true)
    }

    @Test("A mic that sends only zeros for 2 s is noticed; any sound and it isn't")
    func onlyZeros() {
        for _ in 0..<15 { mic.say(0) }
        drain()
        #expect(!listener.heardOnlyZeros(for: 2))  // 1.5 s so far
        for _ in 0..<6 { mic.say(0) }
        drain()
        #expect(listener.heardOnlyZeros(for: 2))
        mic.say(0.001)
        drain()
        #expect(!listener.heardOnlyZeros(for: 2))
    }

    @Test("While Morse plays, a wake needs a higher score; after, the usual one")
    func threshold() {
        listener.require(1.5)
        mic.say(0.5)
        drain()
        #expect(wakes.list.isEmpty)
        listener.require(0.5)
        mic.say(0.5)
        drain()
        #expect(wakes.list.count == 1)
    }

    @Test("What was said since a moment comes back at 16 kHz, from what's held")
    func samplesSince() {
        mic.say(0.02)
        let from = mic.say(0.02)
        mic.say(0.3)
        mic.say(0.3)
        let samples = listener.samples(since: from)
        #expect(abs(samples.count - 3_200) <= 64)
        #expect(listener.samples(since: mic.say(0.02)).isEmpty)
    }

    @Test("The recorder gets the audio from just before the phrase, then live audio, from the same mic")
    func handOver() throws {
        for _ in 0..<5 { mic.say(0.02) }
        let before = mic.say(0.02)  // the moment the recording should start after
        let phrase = mic.say(0.5)
        drain()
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
        drain()
        #expect(detector.fed == fedBefore)
        #expect(detector.resets >= 1)
        mic.say(0.5)
        drain()
        #expect(wakes.list.count == 2)
    }

    @Test("Turned off mid-dictation: the dictation keeps its audio, then the mic closes and nothing is held")
    func stopDuringDictation() throws {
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
        drain()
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
            try await Task.sleep(for: .milliseconds(37))  // timing-ok: stop/start stress loop; any timing passes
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
