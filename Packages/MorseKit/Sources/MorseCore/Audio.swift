import Foundation
import MorseTextCore

/// Shared facts about the audio Morse works with.
public enum Audio {
    /// Every speech model we use wants 16 kHz mono Float32.
    public static let sampleRate = 16_000

    /// Below this loudness (RMS) there's no speech. Models turn silence into
    /// "You" or "Thank you.", so silence never reaches them.
    public static let silence: Float = 0.002

    /// A second quieter than this (RMS) counts as nobody talking, for stopping
    /// hands-free listening. Above a quiet room's hum, below soft speech.
    public static let quiet: Float = 0.01

    /// Clips shorter than this are a mis-press, not speech.
    public static let shortest = sampleRate / 5

    /// With this many seconds missing, there may be a hole in what was said. In Core (take.blood), for Omarchy too.
    public static let gap = Double(morse_text_take_gap()) / 1e9

    /// Seconds without any sound, even silence, before the microphone counts as gone.
    public static let stalledAfter = Double(morse_text_take_stalled()) / 1e9

    /// Root mean square of the clip. A blocked microphone gives exact zeros.
    public static func loudness(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(Float(0)) { $0 + $1 * $1 }
        return (sum / Float(samples.count)).squareRoot()
    }

    /// What a clip holds, judged 100 ms at a time in Core (hear.blood), for Omarchy too.
    public enum Holds: UInt64, Sendable {
        case speech = 1
        case silence
        /// Exact zeros: a blocked microphone.
        case nothing
        /// A mis-press.
        case tooShort
    }

    public static func holds(_ samples: [Float]) -> Holds { heard(samples).holds }

    private static func heard(_ samples: [Float]) -> (holds: Holds, talking: Range<Int>, keep: Int) {
        var spans: [UInt64] = [0, 0, 0]
        let code = samples.withUnsafeBufferPointer { sound in
            spans.withUnsafeMutableBufferPointer {
                morse_text_heard(sound.baseAddress, sound.count, $0.baseAddress, $0.count)
            }
        }
        return (Holds(rawValue: code) ?? .silence, Int(spans[0])..<Int(spans[1]), Int(spans[2]))
    }

    /// Cuts the quiet off the end, keeping a second after the last words, so a
    /// hands-free clip that stopped after two minutes of silence reaches the
    /// model as just the talking. A clip without any is returned as is, for the
    /// pipeline to judge (a blocked mic, or nobody talking).
    public static func trimmingQuietEnd(_ samples: [Float]) -> [Float] {
        Array(samples.prefix(heard(samples).keep))
    }

    /// How long the user spoke: the clip without the quiet before the first words and after
    /// the last. 0 for a clip quiet throughout.
    public static func speakingSeconds(_ samples: [Float]) -> Double {
        Double(heard(samples).talking.count) / Double(sampleRate)
    }

    /// Pads with silence up to `seconds`. Models do badly on very short clips.
    public static func padded(_ samples: [Float], toSeconds seconds: Double = 1.1) -> [Float] {
        let minimum = Int(Double(sampleRate) * seconds)
        guard samples.count < minimum else { return samples }
        return samples + Array(repeating: 0, count: minimum - samples.count)
    }
}
