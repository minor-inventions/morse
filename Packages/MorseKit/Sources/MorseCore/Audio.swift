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

    /// Cuts the quiet off the end, keeping a second after the last sound, so a
    /// hands-free clip that stopped after two minutes of silence reaches the
    /// model as just the talking. "Quiet" is judged against the clip's own
    /// loudest moment, 100 ms at a time: on a quiet mic, soft last words are
    /// still far louder than the room, and are kept. A clip that's quiet all
    /// the way through is returned as is, for the pipeline to judge (a blocked
    /// mic, or nobody talking).
    public static func trimmingQuietEnd(_ samples: [Float]) -> [Float] {
        let frame = sampleRate / 10
        let levels = stride(from: 0, to: samples.count, by: frame).map { start in
            loudness(Array(samples[start..<min(samples.count, start + frame)]))
        }
        guard let loudest = levels.max(), loudest >= silence else { return samples }
        let sound = min(quiet, max(silence, loudest * 0.05))
        guard let last = levels.lastIndex(where: { $0 >= sound }) else { return samples }
        return Array(samples[..<min(samples.count, (last + 1) * frame + sampleRate)])
    }

    /// How long the user spoke: the clip without the quiet before the first sound and after
    /// the last, judged like `trimmingQuietEnd`, 100 ms at a time. 0 for a clip quiet throughout.
    public static func speakingSeconds(_ samples: [Float]) -> Double {
        let frame = sampleRate / 10
        let levels = stride(from: 0, to: samples.count, by: frame).map { start in
            loudness(Array(samples[start..<min(samples.count, start + frame)]))
        }
        guard let loudest = levels.max(), loudest >= silence else { return 0 }
        let sound = min(quiet, max(silence, loudest * 0.05))
        guard let first = levels.firstIndex(where: { $0 >= sound }), let last = levels.lastIndex(where: { $0 >= sound })
        else { return 0 }
        let end = min(samples.count, (last + 1) * frame)
        return Double(end - first * frame) / Double(sampleRate)
    }

    /// Pads with silence up to `seconds`. Models do badly on very short clips.
    public static func padded(_ samples: [Float], toSeconds seconds: Double = 1.1) -> [Float] {
        let minimum = Int(Double(sampleRate) * seconds)
        guard samples.count < minimum else { return samples }
        return samples + Array(repeating: 0, count: minimum - samples.count)
    }
}
