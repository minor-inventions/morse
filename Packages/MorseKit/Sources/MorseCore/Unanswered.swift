import Foundation

/// Why a take ended with nothing pasted and nothing asked, for the log: a reason and
/// levels, never what was said.
public enum Unanswered: String, Sendable {
    /// `DictationEnd` heard nothing loud after the wake phrase within `firstWordWithin`.
    case nothingSaid = "nothing said after the phrase"
    /// Too short, or too quiet all through, to transcribe.
    case silence = "too quiet to transcribe"
    /// Transcribed, but nothing was left once the wake phrase was cut.
    case noWords = "no words"
    /// The mic sent exact zeros: muted, or a device that stopped without saying so.
    case micSilent = "the mic sent digital silence"

    /// The reason for a skipped take: digital silence after the phrase wins, then nothing
    /// said within the wait, then what the pipeline said.
    public static func reason(silence: Bool, after: AfterPhrase?, nothingSaid: Bool) -> Unanswered {
        if after?.digitalSilence == true { return .micSilent }
        if nothingSaid { return .nothingSaid }
        return silence ? .silence : .noWords
    }
}

/// What a recording held after the wake phrase (or after the key, with `start` 0), measured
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

    /// `start`: the sample the phrase ended at (the wake's pre-roll).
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

/// When the wake word's mic has gone dead (docs/adr/0018-wake-word.md): no chunk for
/// `deadAfter`, or only exact zeros for that long. A real mic always has some noise.
public enum MicHealth: String, Sendable {
    case noAudio = "no audio"
    case digitalSilence = "only digital silence"
    /// No mic at all (one failed to open); never while `use` swaps one for another.
    case closed = "no mic open"

    public static let deadAfter = 3.0

    /// `sinceChunk`: seconds since the last chunk; `sinceSound`: since the last chunk that
    /// wasn't all zeros. Nil while it's alive.
    public static func check(sinceChunk: Double, sinceSound: Double) -> MicHealth? {
        if sinceChunk > deadAfter { return .noAudio }
        if sinceSound > deadAfter { return .digitalSilence }
        return nil
    }
}
