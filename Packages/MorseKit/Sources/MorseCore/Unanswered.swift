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
    public static func reason(silence: Bool, levels: TakeLevels?, nothingSaid: Bool) -> Unanswered {
        if levels?.digitalSilence == true { return .micSilent }
        if nothingSaid { return .nothingSaid }
        return silence ? .silence : .noWords
    }
}

/// What a recording held, measured 100 ms at a time on 16 kHz audio: levels and counts only.
public struct TakeLevels: Equatable, Sendable {
    /// Seconds of audio.
    public let seconds: Double
    /// The loudest 100 ms (RMS).
    public let loudest: Float
    /// How many 100 ms slices were exact zeros, of `slices`.
    public let zeros: Int
    public let slices: Int

    public init(_ samples: [Float]) {
        let frame = Audio.sampleRate / 10
        let levels = stride(from: 0, to: samples.count, by: frame).map {
            Audio.loudness(Array(samples[$0..<min(samples.count, $0 + frame)]))
        }
        seconds = Double(samples.count) / Double(Audio.sampleRate)
        loudest = levels.max() ?? 0
        zeros = levels.filter { $0 == 0 }.count
        slices = levels.count
    }

    /// A second or more, nearly all of it exact zeros.
    public var digitalSilence: Bool { slices >= 10 && Double(zeros) >= Double(slices) * 0.9 }

    /// For the log: "4.1 s, loudest 0.0012, 0 of 41 slices zero".
    public var summary: String {
        String(format: "%.1f s, loudest %.4f, %d of %d slices zero", seconds, loudest, zeros, slices)
    }
}
