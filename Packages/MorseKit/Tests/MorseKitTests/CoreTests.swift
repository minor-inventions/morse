import Foundation
import Testing

@testable import MorseCore

@Suite struct TranscriptTests {
    @Test func dropsNoiseMarkers() {
        #expect(Transcript.clean(" [BLANK_AUDIO]") == "")
        #expect(Transcript.clean(" Fix the bug (keyboard clicking) in  lib.rs") == "Fix the bug in lib.rs")
    }

    @Test func leavesPlainTextAlone() {
        #expect(Transcript.clean("Open a PR on GitHub.") == "Open a PR on GitHub.")
    }
}

@Suite struct AudioTests {
    @Test func blockedMicIsSilentToTheBit() {
        #expect(Audio.loudness(Array(repeating: 0, count: 16_000)) == 0)
        #expect(Audio.loudness([]) == 0)
    }

    @Test func speechIsLouderThanSilence() {
        let tone = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }
        #expect(Audio.loudness(tone) > Audio.silence)
    }

    @Test func padsShortClips() {
        #expect(Audio.padded([1, 1]).count == Int(Double(Audio.sampleRate) * 1.1))
        let long = Array(repeating: Float(1), count: 40_000)
        #expect(Audio.padded(long) == long)
    }
}
