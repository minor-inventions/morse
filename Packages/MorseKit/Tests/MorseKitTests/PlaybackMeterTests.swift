import MorseCore
import Testing

@testable import MorseVoice

struct PlaybackMeterTests {
    @Test(arguments: [16_000, 24_000, 44_100])
    func followsSentence(rate: Int) {
        let silence = [Float](repeating: 0, count: rate / 20)
        let speech = [Float](repeating: 0.0625, count: rate / 20)
        let audio = SpokenAudio(samples: silence + speech + silence, sampleRate: Double(rate))
        #expect(audio.playbackLoudness(at: 0) == 0)
        #expect(audio.playbackLoudness(at: 0.05) == 0.0625)
        #expect(audio.playbackLoudness(at: 0.10) == 0)
        #expect(audio.playbackLoudness(at: 1) == 0)
    }
}
