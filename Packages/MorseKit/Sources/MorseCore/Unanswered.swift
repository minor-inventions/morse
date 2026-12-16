import Foundation

/// Why a take ended with nothing pasted and nothing asked, for the log: a reason and
/// levels, never what was said.
public enum Unanswered: String, Sendable {
    /// `DictationEnd` heard nothing loud within `firstWordWithin`.
    case nothingSaid = "nothing said"
    /// Too short, or too quiet all through, to transcribe.
    case silence = "too quiet to transcribe"
    /// Transcribed, but no words came out.
    case noWords = "no words"
    /// The mic sent exact zeros: muted, or a device that stopped without saying so.
    case micSilent = "the mic sent digital silence"

    /// The reason for a skipped take: digital silence wins, then nothing
    /// said within the wait, then what the pipeline said.
    public static func reason(silence: Bool, after: AfterPhrase?, nothingSaid: Bool) -> Unanswered {
        if after?.digitalSilence == true { return .micSilent }
        if nothingSaid { return .nothingSaid }
        return silence ? .silence : .noWords
    }
}

/// What a recording held after `start` (0: all of it), measured
/// 100 ms at a time on 16 kHz audio: levels and counts only.
public struct AfterPhrase: Equatable, Sendable {
    /// Seconds of audio after the phrase.
    public let seconds: Double
    /// The loudest 100 ms up to the phrase's end (RMS), 0 with no phrase.
    public let phrase: Float
    /// The loudest 100 ms after it.
    public let loudest: Float
    /// How many 100 ms slices after it were exact zeros, of `slices`.
    public let zeros: Int
    public let slices: Int

    /// `start`: the first sample that counts as the take's own.
    public init(_ samples: [Float], start: Int) {
        let frame = Audio.sampleRate / 10
        let cut = min(max(0, start), samples.count)
        func levels(_ part: ArraySlice<Float>) -> [Float] {
            stride(from: part.startIndex, to: part.endIndex, by: frame).map {
                Audio.loudness(Array(part[$0..<min(part.endIndex, $0 + frame)]))
            }
        }
        let before = levels(samples[..<cut])
        let after = levels(samples[cut...])
        seconds = Double(samples.count - cut) / Double(Audio.sampleRate)
        phrase = before.max() ?? 0
        loudest = after.max() ?? 0
        zeros = after.filter { $0 == 0 }.count
        slices = after.count
    }

    /// A second or more after the phrase, nearly all of it exact zeros.
    public var digitalSilence: Bool { slices >= 10 && Double(zeros) >= Double(slices) * 0.9 }

    /// For the log: "4.1 s after the phrase, loudest 0.0012 (phrase 0.0410), 0 of 41 slices zero".
    public var summary: String {
        String(
            format: "%.1f s after the phrase, loudest %.4f (phrase %.4f), %d of %d slices zero", seconds,
            loudest, phrase, zeros, slices)
    }
}

/// When a mic has gone dead.
public enum MicHealth {
    /// Seconds with no audio from a mic that should be sending it.
    public static let deadAfter = 3.0
}
