import AVFoundation
import Testing

@testable import MorseCore
@testable import MorseWake

/// A woken take that ends with no answer says why in the log, with levels only.
@Suite("Unanswered takes") struct UnansweredTests {
    let rate = Audio.sampleRate

    @Test func measuresLevelsAfterThePhrase() {
        let phrase = [Float](repeating: 0.05, count: rate)
        let after = [Float](repeating: 0.001, count: rate * 4)
        let heard = AfterPhrase(phrase + after, start: rate)
        #expect(abs(heard.seconds - 4) < 0.01)
        #expect(abs(heard.phrase - 0.05) < 0.0001)
        #expect(abs(heard.loudest - 0.001) < 0.0001)
        #expect(heard.slices == 40)
        #expect(heard.zeros == 0)
        #expect(!heard.digitalSilence)
    }

    @Test func zerosAfterThePhraseAreTheMic() {
        let heard = AfterPhrase(
            [Float](repeating: 0.05, count: rate) + [Float](repeating: 0, count: rate * 3), start: rate)
        #expect(heard.digitalSilence)
        #expect(Unanswered.reason(silence: false, after: heard, nothingSaid: true) == .micSilent)
    }

    @Test func reasons() {
        let quiet = AfterPhrase([Float](repeating: 0.001, count: rate * 3), start: 0)
        #expect(Unanswered.reason(silence: false, after: quiet, nothingSaid: true) == .nothingSaid)
        #expect(Unanswered.reason(silence: true, after: quiet, nothingSaid: false) == .silence)
        #expect(Unanswered.reason(silence: false, after: quiet, nothingSaid: false) == .noWords)
        #expect(Unanswered.reason(silence: false, after: nil, nothingSaid: false) == .noWords)
    }

    @Test func summaryHasNumbersOnly() {
        let summary = AfterPhrase([Float](repeating: 0.02, count: rate * 2), start: rate).summary
        #expect(summary == "1.0 s after the phrase, loudest 0.0200 (phrase 0.0200), 0 of 10 slices zero")
    }

    @Test func deadMic() {
        #expect(MicHealth.check(sinceChunk: 0.1, sinceSound: 0.1) == nil)
        #expect(MicHealth.check(sinceChunk: 3.5, sinceSound: 3.5) == .noAudio)
        #expect(MicHealth.check(sinceChunk: 0.1, sinceSound: 3.5) == .digitalSilence)
    }

    @Test func allZeroChunks() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480))
        chunk.frameLength = 480
        for index in 0..<480 { chunk.floatChannelData![0][index] = 0 }
        #expect(Audio.allZero(chunk))
        chunk.floatChannelData![0][100] = 0.0001
        #expect(!Audio.allZero(chunk))
    }
}
