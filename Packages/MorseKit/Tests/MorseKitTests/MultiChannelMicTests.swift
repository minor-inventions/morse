import AVFoundation
import Testing

@testable import MorseAudio
@testable import MorseCore

/// A USB mic under voice processing reports 4 discrete channels (Savi's, 2026-12-09).
/// Converted straight to mono they came out as silence, so Morse heard nothing while the
/// canceller ran: no barge-in, no follow-up.
@Suite struct MultiChannelMicTests {
    /// 100 ms at 48 kHz, 4 channels, a tone on `voice` only.
    func chunk(voice: Int, interleaved: Bool) throws -> AVAudioPCMBuffer {
        let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 4))
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: 48_000, interleaved: interleaved, channelLayout: layout)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        buffer.frameLength = 4800
        let data = try #require(buffer.floatChannelData)
        for frame in 0..<4800 {
            let value = Float(0.3 * sin(Double(frame) / 7))
            if interleaved { data[0][frame * 4 + voice] = value } else { data[voice][frame] = value }
        }
        return buffer
    }

    @Test(arguments: [false, true], [0, 2])
    func resamplerHearsTheVoiceChannel(interleaved: Bool, voice: Int) throws {
        let chunk = try chunk(voice: voice, interleaved: interleaved)
        let resampler = try #require(Resampler(from: chunk.format))
        let samples = resampler.convert(chunk) + resampler.flush()
        #expect(samples.count > 1400)
        #expect(Audio.loudness(samples) > 0.15)  // a 0.3 tone's RMS is about 0.21
    }

    @Test func loudestChannelIsTaken() throws {
        let mono = try #require(Audio.loudestChannel(try chunk(voice: 3, interleaved: false)))
        #expect(mono.format.channelCount == 1)
        #expect(mono.frameLength == 4800)
        #expect(mono.floatChannelData![0][100] == Float(0.3 * sin(100.0 / 7)))
    }

    @Test func meterLogsOnceASecond() throws {
        let meter = Meter()
        let chunk = try chunk(voice: 2, interleaved: false)
        for _ in 0..<9 { #expect(meter.add(chunk) == nil) }
        let line = try #require(meter.add(chunk))
        #expect(line.hasPrefix("input level 0.21"))
        #expect(line.hasSuffix("on channel 2 of 4, 3 silent"))
    }
}
