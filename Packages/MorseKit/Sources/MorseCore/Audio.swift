import Foundation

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
    public static let shortest = sampleRate / 4

    /// Root mean square of the clip. A blocked microphone gives exact zeros.
    public static func loudness(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(Float(0)) { $0 + $1 * $1 }
        return (sum / Float(samples.count)).squareRoot()
    }

    /// Cuts quiet seconds off the end, keeping one, so a hands-free clip that
    /// stopped after two minutes of silence reaches the model as just the
    /// talking. A clip that's quiet all the way through is returned as is, for
    /// the pipeline to judge (a blocked mic, or nobody talking).
    public static func trimmingQuietEnd(_ samples: [Float]) -> [Float] {
        var end = samples.count
        while end > 0 {
            let start = max(0, end - sampleRate)
            if loudness(Array(samples[start..<end])) >= quiet { break }
            end = start
        }
        guard end > 0 else { return samples }
        return Array(samples[..<min(samples.count, end + sampleRate)])
    }

    /// Pads with silence up to `seconds`. Models do badly on very short clips.
    public static func padded(_ samples: [Float], toSeconds seconds: Double = 1.1) -> [Float] {
        let minimum = Int(Double(sampleRate) * seconds)
        guard samples.count < minimum else { return samples }
        return samples + Array(repeating: 0, count: minimum - samples.count)
    }
}
