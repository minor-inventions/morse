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

    @Test("Stopping right as the talking ends keeps the last chunk, still on its way")
    func stopKeepsTheFinalChunk() throws {
        let recorder = Recorder()
        // 0.95 s: the last 50 ms are in a chunk that isn't handed over until 1.0 s.
        // A plain sleep: Task.sleep may oversleep past 1.0 s and hide the bug.
        try recorder.start(from: PlayedAudio(tone(0.95)))
        usleep(955_000)
        let heard = recorder.stop()
        let wanted = Int(0.95 * Double(Audio.sampleRate))
        #expect(heard.count >= wanted - 16)  // the converter's last millisecond at most
        // The very end of the tone is there, not silence.
        let end = Array(heard[(wanted - 480)..<(wanted - 16)])
        #expect(Audio.loudness(end) > 0.05)
    }

    @Test("Stop waits for the last chunk no longer than it takes to come")
    func stopWaitsBriefly() async throws {
        let recorder = Recorder()
        try recorder.start(from: PlayedAudio(tone(2)))
        try await Task.sleep(for: .milliseconds(430))
        let started = ContinuousClock.now
        _ = recorder.stop()
        #expect(started.duration(to: .now) <= Recorder.longestTailWait + .milliseconds(20))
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
