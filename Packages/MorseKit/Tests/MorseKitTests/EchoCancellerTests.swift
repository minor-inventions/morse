import AVFoundation
import Foundation
import Testing

@testable import MorseAudio
@testable import MorseCore
@testable import MorseSpeech
@testable import MorseWake

/// Morse cancels its own echo with an on-Mac model in conversations on speakers
/// (docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md). Recorded clips only:
/// no mic, no speakers.
@Suite("Echo canceller")
struct EchoCancellerTests {
    static let rate = Double(Audio.sampleRate)

    @Test("Both conversation routes can reuse a player after a rate change and a stop")
    func restartPlayer() throws {
        let playback = ConversationPlayer()
        let engine = playback.engine
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        defer { engine.disableManualRenderingMode() }
        for rate in [24_000.0, 16_000] {
            #expect(throws: RecorderError.noMicrophone) { try playback.voice(at: rate) }
            try playback.prepare()
            let mixer = engine.mainMixerNode
            mixer.installTap(onBus: 0, bufferSize: 1024, format: nil) { _, _ in }
            try playback.start(tapping: mixer)
            let route = try playback.voice(at: rate)
            #expect(route.format.channelCount == 1 && route.player.outputFormat(forBus: 0).sampleRate == rate)
            playback.stop()
            #expect(!engine.isRunning && !playback.isRunning)
        }
    }

    /// Host time `seconds` after `base`.
    static func host(_ seconds: Double, after base: UInt64 = 1_000_000_000) -> UInt64 {
        base + AVAudioTime.hostTime(forSeconds: seconds)
    }

    @Test("What played comes back for the moments a mic chunk covers, and silence where nothing did")
    func referenceLinesUp() {
        let played = PlayedReference()
        let tone = (0..<1600).map { Float($0 % 100) / 100 }
        played.add(tone, at: Self.host(1.0))
        // The 0.1 s from 1.0 s.
        #expect(played.take(1600, endingAt: Self.host(1.1)) == tone)
        // Half before it played, half while it did.
        let half = played.take(1600, endingAt: Self.host(1.05))
        #expect(half.prefix(800).allSatisfy { $0 == 0 })
        #expect(Array(half.suffix(800)) == Array(tone.prefix(800)))
        // Long after: nothing.
        #expect(played.take(320, endingAt: Self.host(3.0)).allSatisfy { $0 == 0 })
    }

    @Test("Jitter of a few samples is ignored; a gap is silence; a clock running ahead overwrites")
    func referenceKeepsTime() {
        let played = PlayedReference()
        let ones = [Float](repeating: 1, count: 1600)
        let twos = [Float](repeating: 2, count: 1600)
        played.add(ones, at: Self.host(0))
        // 3 ms late by its host time: still placed right after.
        played.add(twos, at: Self.host(0.103))
        let joined = played.take(3200, endingAt: Self.host(0.2))
        #expect(joined == ones + twos)
        // 0.5 s later: the gap between played nothing.
        played.add(ones, at: Self.host(0.7))
        #expect(played.take(1600, endingAt: Self.host(0.6)).allSatisfy { $0 == 0 })
        #expect(played.take(1600, endingAt: Self.host(0.8)) == ones)
        // 50 ms early (the output's clock ran ahead): replaces the overlap.
        played.add(twos, at: Self.host(0.75))
        #expect(played.take(800, endingAt: Self.host(0.75)) == Array(ones.prefix(800)))
        #expect(played.take(1600, endingAt: Self.host(0.85)) == twos)
        played.clear()
        #expect(played.take(320, endingAt: Self.host(0.85)).allSatisfy { $0 == 0 })
    }

    @Test("Only the last few seconds are held")
    func referenceForgets() {
        let played = PlayedReference()
        let second = [Float](repeating: 0.5, count: Int(Self.rate))
        for index in 0..<6 { played.add(second, at: Self.host(Double(index))) }
        #expect(played.take(1600, endingAt: Self.host(6.0)).allSatisfy { $0 == 0.5 })
        #expect(played.take(1600, endingAt: Self.host(1.1)).allSatisfy { $0 == 0 })
    }

    @Test("Model output gets the host time of the mic audio it matches")
    func timeline() {
        var timeline = Timeline()
        timeline.took(320, until: Self.host(0.02))
        timeline.took(320, until: Self.host(0.04))
        // The model held back 256 of the first 640: the 384 out end 256 samples before 0.04 s.
        let end = timeline.gave(384)
        #expect(
            end.map {
                abs(AVAudioTime.seconds(forHostTime: $0) - AVAudioTime.seconds(forHostTime: Self.host(0.024))) < 1e-4
            } == true)
        let rest = timeline.gave(256)
        #expect(rest == Self.host(0.04))
    }

    @Test("The stage hands on the mic at 16 kHz without what played, in order, with host times")
    func stage() async throws {
        let mic = (0..<16_000).map { sin(Float($0) * 0.05) * 0.3 }
        let played = PlayedReference()
        played.add(mic, at: Self.host(0))
        let source = ClipSource(mic, rate: Self.rate, base: Self.host(0))
        let stage = CancelledMic(mic: source, reference: played, canceller: Subtracting())
        let heard = Heard()
        _ = try stage.start { chunk, end in heard.add(chunk, end) }
        try await heard.wait(for: 16_000 - Subtracting.lag)
        stage.stop()
        #expect(heard.samples.count == 16_000 - Subtracting.lag)
        #expect(heard.samples.allSatisfy { abs($0) < 1e-6 })
        #expect(heard.ends == heard.ends.sorted())
        #expect(heard.format?.sampleRate == Self.rate && heard.format?.channelCount == 1)
        #expect(stage.failure == nil)
    }

    @Test("If the model fails, the rest goes through as the mic heard it, and the stage says so")
    func modelFails() async throws {
        let mic = [Float](repeating: 0.2, count: 3200)
        let source = ClipSource(mic, rate: Self.rate, base: Self.host(0))
        let stage = CancelledMic(mic: source, reference: PlayedReference(), canceller: Failing())
        let heard = Heard()
        _ = try stage.start { chunk, end in heard.add(chunk, end) }
        try await heard.wait(for: 3200)
        stage.stop()
        #expect(heard.samples.allSatisfy { $0 == 0.2 })
        #expect(stage.failure == "model failed (Broken)")
    }

    @Test("The meter reports how much went while Morse played, and the model's share of a core")
    func meter() {
        let meter = EchoMeter()
        let loud = [Float](repeating: 0.1, count: 8000)
        #expect(meter.add(mic: loud, reference: loud, out: loud.map { $0 / 100 }, took: 0.025) == nil)
        #expect(
            meter.add(mic: loud, reference: loud, out: loud.map { $0 / 100 }, took: 0.025)
                == "40 dB removed while Morse played, 5% of a core")
        #expect(meter.add(mic: loud, reference: [Float](repeating: 0, count: 8000), out: loud, took: 0) == nil)
        #expect(
            meter.add(mic: loud, reference: [Float](repeating: 0, count: 8000), out: loud, took: 0)
                == "Morse silent, 0% of a core")
    }

    /// The recorded clips: Morse's Kokoro answer through monitor speakers on their own clock,
    /// louder at the mic than the reader who cuts in at about 4.4 s. Audio never goes in the
    /// repo, so `research/own-voice/fixture.py` writes them on this Mac; with them and the
    /// model here, this runs in `just check`.
    @Test(
        "On recorded clips the model leaves no echo to dip at, and the user still dips Morse within 0.6 s",
        .enabled(if: LocalVqeCanceller.isDownloaded && Clip.isOnThisMac))
    func recordedClips() async throws {
        let clip = try Clip.load()
        // Without it, the room's rule dips at Morse's own voice: the clip is a hard one.
        var raw = BargeIn.afterModel(background: 0.003)
        #expect(Self.firstDip(raw: &raw, clip.mic) ?? 99 < clip.userStarts)

        let canceller = try await LocalVqeCanceller.load()
        let played = PlayedReference()
        let base = Self.host(0)
        let source = ClipSource(clip.mic, rate: Self.rate, base: base) { start, count in
            // What played reaches the reference as it's rendered, before the mic hears it.
            played.add(
                Array(clip.reference[start..<min(clip.reference.count, start + count)]),
                at: Self.host(Double(start) / Self.rate, after: base))
        }
        let stage = CancelledMic(mic: source, reference: played, canceller: canceller)
        let heard = Heard()
        _ = try stage.start { chunk, end in heard.add(chunk, end) }
        try await heard.wait(for: clip.mic.count - 512, timeout: 30)
        stage.stop()
        let out = heard.samples
        #expect(stage.failure == nil)

        // Echo alone: before the reader starts, the cleaned mic is far below the raw one.
        let echo = Int(1.0 * Self.rate)..<Int(4.0 * Self.rate)
        let removed = 20 * log10(Audio.loudness(Array(clip.mic[echo])) / max(Audio.loudness(Array(out[echo])), 1e-9))
        #expect(removed > 20, "removed \(removed) dB")

        // The gate as the app runs it behind the model: no dip before the reader, one soon after.
        var rules = BargeIn.afterModel(background: 0.003)
        let dip = Self.firstDip(raw: &rules, out)
        #expect(dip.map { $0 > clip.userStarts } == true, "dipped at \(dip ?? -1) s")
        #expect(
            dip.map { $0 - clip.userStarts < 0.6 } == true,
            "dipped at \(dip ?? -1) s, levels \(Self.levels(out, from: clip.userStarts - 0.2))")
    }

    /// 50 ms levels from `from` seconds, for a failure's message.
    static func levels(_ samples: [Float], from: Double) -> String {
        let slice = Int(0.05 * rate)
        let start = Int(from * rate)
        return stride(from: start, to: min(samples.count - slice, start + 30 * slice), by: slice)
            .map { String(format: "%.3f", Audio.loudness(Array(samples[$0..<$0 + slice]))) }.joined(separator: " ")
    }

    /// When `rules` first dip over `samples`, fed 50 ms slices as the app does.
    static func firstDip(raw rules: inout BargeIn, _ samples: [Float]) -> Double? {
        let slice = Int(0.05 * rate)
        for start in stride(from: 0, to: samples.count - slice, by: slice) {
            let time = Double(start + slice) / rate
            if case .duck? = rules.heard(loudness: Audio.loudness(Array(samples[start..<start + slice])), at: time) {
                return time
            }
        }
        return nil
    }
}

/// The recorded clips in Resources/Echo.
private struct Clip {
    let mic: [Float]
    let reference: [Float]
    let userStarts: Double

    /// Whether fixture.py has written the clips here.
    static var isOnThisMac: Bool {
        Bundle.module.url(forResource: "Echo", withExtension: nil).map {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("mic.wav").path)
        } ?? false
    }

    static func load() throws -> Clip {
        let folder = try #require(Bundle.module.url(forResource: "Echo", withExtension: nil))
        let info = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("echo.json")))
        let starts = try #require((info as? [String: Any])?["userStarts"] as? Double)
        return Clip(
            mic: try read(folder.appendingPathComponent("mic.wav")),
            reference: try read(folder.appendingPathComponent("reference.wav")), userStarts: starts)
    }

    static func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
}

/// A recorded clip as a mic, all at once: 20 ms chunks with the host times they'd have had.
/// `before` runs ahead of each chunk (what played over it reaching the reference).
private final class ClipSource: AudioSource, @unchecked Sendable {
    // @unchecked: every property is a constant; `before` is called only inside `start`.
    let samples: [Float]
    let format: AVAudioFormat
    let base: UInt64
    let before: (@Sendable (Int, Int) -> Void)?

    init(_ samples: [Float], rate: Double, base: UInt64, before: (@Sendable (Int, Int) -> Void)? = nil) {
        self.samples = samples
        self.format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        self.base = base
        self.before = before
    }

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        let chunk = Int(format.sampleRate * 0.02)
        for start in stride(from: 0, to: samples.count, by: chunk) {
            let count = min(chunk, samples.count - start)
            before?(start, count)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            for index in 0..<count { buffer.floatChannelData![0][index] = samples[start + index] }
            deliver(buffer, EchoCancellerTests.host(Double(start + count) / format.sampleRate, after: base))
        }
        return format
    }

    func stop() {}
}

/// What the stage handed on.
private final class Heard: @unchecked Sendable {
    // @unchecked: everything below is touched only under `lock`.
    private let lock = NSLock()
    private var all: [Float] = []
    private var times: [UInt64] = []
    private var first: AVAudioFormat?

    var samples: [Float] { lock.withLock { all } }
    var ends: [UInt64] { lock.withLock { times } }
    var format: AVAudioFormat? { lock.withLock { first } }

    func add(_ chunk: AVAudioPCMBuffer, _ end: UInt64) {
        let samples = Array(UnsafeBufferPointer(start: chunk.floatChannelData![0], count: Int(chunk.frameLength)))
        lock.withLock {
            all += samples
            times.append(end)
            if first == nil { first = chunk.format }
        }
    }

    func wait(for count: Int, timeout: Double = 5) async throws {
        let deadline = ContinuousClock.now + .seconds(timeout)
        // timing-ok: polls for a condition, capped
        while samples.count < count, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }
}

/// A canceller that subtracts what played, and holds back its first `lag` samples, as the
/// model does.
private final class Subtracting: EchoCancelling, @unchecked Sendable {
    // @unchecked: `held` is touched only in `cancel`, which the stage calls one at a time.
    static let lag = 256
    private var held = lag

    func cancel(mic: [Float], reference: [Float]) async throws -> [Float] {
        let out = zip(mic, reference).map { $0 - $1 }
        let drop = min(held, out.count)
        held -= drop
        return Array(out.dropFirst(drop))
    }
}

private struct Broken: Error {}

private final class Failing: EchoCancelling {
    func cancel(mic: [Float], reference: [Float]) async throws -> [Float] { throw Broken() }
}
