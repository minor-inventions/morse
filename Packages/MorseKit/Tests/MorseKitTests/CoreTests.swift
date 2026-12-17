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
        #expect(Audio.loudness(testTone) > Audio.silence)
    }

    @Test func padsShortClips() {
        #expect(Audio.padded([1, 1]).count == Int(Double(Audio.sampleRate) * 1.1))
        let long = Array(repeating: Float(1), count: 40_000)
        #expect(Audio.padded(long) == long)
    }
}

@Suite struct QuietEndTests {
    let second = Audio.sampleRate
    func tone(_ seconds: Int, level: Float) -> [Float] {
        (0..<(seconds * Audio.sampleRate)).map { Float(sin(Double($0) / 10)) * level * 1.414 }
    }

    @Test("Two minutes of quiet after the talking is cut down to one second")
    func trimsQuietTail() {
        let clip = tone(3, level: 0.05) + tone(120, level: 0.0005)
        let trimmed = Audio.trimmingQuietEnd(clip)
        #expect(trimmed.count == 4 * second)
        #expect(Audio.loudness(trimmed) > Audio.silence)
    }

    @Test("Soft last words on a quiet mic stay: they're quiet, but far louder than the room")
    func keepsSoftEnding() {
        // "Add" said firmly, then "a dash of salt" trailing off, for 2.5 s, then the tap to stop.
        let clip =
            tone(2, level: 0.02) + tone(1, level: 0.004) + tone(1, level: 0.004)
            + Array(tone(1, level: 0.004).prefix(second / 2)) + tone(3, level: 0.0003)
        let trimmed = Audio.trimmingQuietEnd(clip)
        #expect(trimmed.count >= Int(4.5 * Double(second)))
        #expect(trimmed.count <= Int(5.6 * Double(second)))
    }

    @Test("Speaking time leaves out the quiet before the first word and after the last")
    func speakingSeconds() {
        let clip =
            tone(1, level: 0.0005) + tone(2, level: 0.05) + tone(1, level: 0.0005) + tone(1, level: 0.03)
            + tone(3, level: 0.0005)
        #expect(Audio.speakingSeconds(clip) == 4)
        #expect(Audio.speakingSeconds(tone(2, level: 0.0005)) == 0)
        #expect(Audio.speakingSeconds([]) == 0)
    }

    @Test("Quiet in the middle stays")
    func keepsQuietMiddle() {
        let clip = tone(2, level: 0.05) + tone(5, level: 0.0005) + tone(2, level: 0.05)
        #expect(Audio.trimmingQuietEnd(clip).count == clip.count)
    }

    @Test("A question keeps a soft last word beyond the ordinary trim point")
    func questionKeepsSoftLastWord() {
        // "What changed", a hesitation, a soft "today", then the quiet before the 2 s pause.
        let prefix = [Float](repeating: 0.1, count: 16_000)
        let gap = [Float](repeating: 0.001, count: 19_200)
        let lastWord = [Float](repeating: 0.004, count: 1_600)
        let quietEnd = [Float](repeating: 0.001, count: 32_000)
        let clip = prefix + gap + lastWord + quietEnd
        #expect(Audio.trimmingQuietQuestionEnd(clip).count == 52_800)  // one second of room after "today"
        #expect(Audio.trimmingQuietEnd(clip).count == 32_000)  // dictation's ordinary trim
    }

    @Test("A question's soft word in its last 20 ms survives; room noise below silence doesn't count")
    func questionSoftWordAtTheEnd() {
        let prefix = [Float](repeating: 0.1, count: Audio.sampleRate)
        for resumed in [true, false] {
            let lastWord = [Float](repeating: resumed ? 0.004 : 0.001, count: 160)
            let clip = prefix + lastWord + [Float](repeating: 0.001, count: Audio.sampleRate)
            #expect(Audio.trimmingQuietQuestionEnd(clip).count == (resumed ? clip.count : 32_000))
        }
    }

    @Test("All quiet, or a blocked mic, is left for the pipeline to judge")
    func allQuiet() {
        let zeros = [Float](repeating: 0, count: 130 * Audio.sampleRate)
        #expect(Audio.trimmingQuietEnd(zeros).count == zeros.count)
        let hum = tone(10, level: 0.0005)
        #expect(Audio.trimmingQuietEnd(hum).count == hum.count)
    }
}
