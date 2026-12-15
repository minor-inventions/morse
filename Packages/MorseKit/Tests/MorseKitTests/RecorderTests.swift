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
        let recorder = Recorder()
        let tone = tone(0.95)
        // 0.95 s: the last 50 ms are in a chunk that isn't handed over until 1.0 s.
        // A plain sleep: Task.sleep may oversleep past 1.0 s and hide the bug.
        let heard = try await offTheTaskThreads {
            try recorder.start(from: PlayedAudio(tone))
            usleep(955_000)  // timing-ok: oversleeping only hides the bug, never fails the test
            return recorder.stop()
        }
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
