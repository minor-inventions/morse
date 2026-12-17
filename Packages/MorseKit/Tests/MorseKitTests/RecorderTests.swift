import AVFoundation
import Foundation
import MorseCore
import Testing

@testable import MorseAudio

/// The mic hands audio over in chunks of about 100 ms, each only once it's
/// been heard in full. These play a clip through `PlayedAudio`, which does the same.
@Suite struct RecorderTests {
    /// A 48 kHz tone `seconds` long: the end of what was said.
    func tone(_ seconds: Double) -> [Float] {
        (0..<Int(seconds * 48_000)).map { Float(sin(Double($0) / 7)) * 0.1 }
    }

    /// Runs blocking work (sleeps, `Recorder.stop()`'s wait) on a thread of its own,
    /// not the shared task threads other tests' timers need. Like the app's audio queue.
    func offTheTaskThreads<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            Thread { continuation.resume(with: Result { try work() }) }.start()
        }
    }

    @Test("Stopping right as the talking ends keeps the last chunk, still on its way")
    func stopKeepsTheFinalChunk() async throws {
        // The clock stands still at the moment of stopping, so the tail wait never runs out:
        // stop() has the last chunk only if it waits for it.
        let clock = StoppedClock(at: 1_000_000_000)
        let recorder = Recorder(mic: { Microphone() }, hostTime: clock.read)
        let source = HandedAudio()
        try recorder.start(from: source)
        // 0.95 s said before stopping, in chunks of 100 ms: nine are in, and the tenth, which
        // holds the last 50 ms, is still on its way. It comes once stop() has noted the time.
        let said = tone(0.95) + Array(repeating: 0, count: 2_400)
        let began = clock.now - AVAudioTime.hostTime(forSeconds: 0.95)
        for index in 0..<9 { source.hand(said, chunk: index, began: began) }
        clock.onNextRead { Thread { source.hand(said, chunk: 9, began: began) }.start() }
        let heard = try await offTheTaskThreads { recorder.stop() }
        let wanted = Int(0.95 * Double(Audio.sampleRate))
        #expect(heard.count >= wanted - 16)  // the converter's last millisecond at most
        // The very end of the tone is there, not silence.
        let end = Array(heard[(wanted - 480)..<(wanted - 16)])
        #expect(Audio.loudness(end) > 0.05)
    }

    @Test("TRIAL the last chunk stalls 500 ms, past the tail wait")
    func trialStalledTail() async throws {
        // The clock stands still at the moment of stopping, so the tail wait never runs out:
        // stop() has the last chunk only if it waits for it.
        let clock = StoppedClock(at: 1_000_000_000)
        let recorder = Recorder(mic: { Microphone() }, hostTime: clock.read)
        let source = HandedAudio()
        try recorder.start(from: source)
        // 0.95 s said before stopping, in chunks of 100 ms: nine are in, and the tenth, which
        // holds the last 50 ms, is still on its way. It comes once stop() has noted the time.
        let said = tone(0.95) + Array(repeating: 0, count: 2_400)
        let began = clock.now - AVAudioTime.hostTime(forSeconds: 0.95)
        for index in 0..<9 { source.hand(said, chunk: index, began: began) }
        clock.onNextRead {
            Thread {
                usleep(500_000)  // timing-ok: TRIAL, a stall longer than the tail wait
                source.hand(said, chunk: 9, began: began)
            }.start()
        }
        let heard = try await offTheTaskThreads { recorder.stop() }
        let wanted = Int(0.95 * Double(Audio.sampleRate))
        #expect(heard.count >= wanted - 16)  // the converter's last millisecond at most
        // The very end of the tone is there, not silence.
        let end = Array(heard[(wanted - 480)..<(wanted - 16)])
        #expect(Audio.loudness(end) > 0.05)
    }

    @Test(
        "Stop waits for the last chunk no longer than it takes to come",
        .needsRealMac("a time budget on real-time audio"))
    func stopWaitsBriefly() async throws {
        let recorder = Recorder()
        try recorder.start(from: PlayedAudio(tone(2)))
        try await Task.sleep(for: .milliseconds(430))  // timing-ok: lets real-time audio play into the recorder
        let took = try await offTheTaskThreads {
            let started = ContinuousClock.now
            _ = recorder.stop()
            return started.duration(to: .now)
        }
        #expect(took <= Recorder.longestTailWait + .milliseconds(100))  // room for a busy CI machine
    }

    @Test("Converting 48 kHz stereo to 16 kHz mono loses nothing at the end")
    func resamplerKeepsTheTail() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let resampler = try #require(Resampler(from: format))
        var out: [Float] = []
        for _ in 0..<10 {
            let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800))
            chunk.frameLength = 4_800
            for channel in 0..<2 {
                for index in 0..<4_800 { chunk.floatChannelData![channel][index] = 0.1 }
            }
            out += resampler.convert(chunk)
        }
        let beforeFlush = out.count
        out += resampler.flush()
        #expect(out.count == 16_000)
        #expect(beforeFlush < 16_000)
    }
}

/// Audio the test hands over a chunk at a time, each stamped the way the mic does: with the
/// host time just after its last frame.
private final class HandedAudio: AudioSource, @unchecked Sendable {
    // @unchecked: `deliver` is only touched under `lock`.
    static let chunk = 4_800
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    private let lock = NSLock()
    private var deliver: (@Sendable (AVAudioPCMBuffer, UInt64) -> Void)?

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        lock.withLock { self.deliver = deliver }
        return format
    }

    func stop() { lock.withLock { deliver = nil } }

    /// Chunk `index` of `samples`, which began at host time `began`.
    func hand(_ samples: [Float], chunk index: Int, began: UInt64) {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.chunk))!
        buffer.frameLength = AVAudioFrameCount(Self.chunk)
        for frame in 0..<Self.chunk { buffer.floatChannelData![0][frame] = samples[index * Self.chunk + frame] }
        let end = began + AVAudioTime.hostTime(forSeconds: Double((index + 1) * Self.chunk) / format.sampleRate)
        lock.withLock { deliver }?(buffer, end)
    }
}

/// A host clock standing still at `now`. Work given to `onNextRead` runs once, on the next read.
private final class StoppedClock: @unchecked Sendable {
    // @unchecked: `next` is only touched under `lock`.
    let now: UInt64
    private let lock = NSLock()
    private var next: (@Sendable () -> Void)?

    init(at now: UInt64) { self.now = now }

    var read: @Sendable () -> UInt64 {
        { [self] in
            lock.withLock { () -> (@Sendable () -> Void)? in
                defer { next = nil }
                return next
            }?()
            return now
        }
    }

    func onNextRead(_ work: @escaping @Sendable () -> Void) { lock.withLock { next = work } }
}
