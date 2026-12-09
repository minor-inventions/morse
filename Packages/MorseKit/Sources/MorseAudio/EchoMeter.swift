import Foundation
import MorseCore

/// The echo canceller's numbers, once a second of audio, for live tests (ADR 0044,
/// decision 6): how much quieter the mic got while Morse played, and the model's share of
/// one core. Levels and a share only, never audio.
final class EchoMeter {
    /// What played counts as Morse talking above this level.
    static let playing: Float = 0.005

    private var micEnergy: Float = 0
    private var outEnergy: Float = 0
    private var seconds = 0.0
    private var busy = 0.0
    private var playingSeconds = 0.0

    /// One piece: what the mic heard, what played over it, what the model gave back, and
    /// how long the model took. A line once a second of mic audio, else nil.
    func add(mic: [Float], reference: [Float], out: [Float], took: Double) -> String? {
        let length = Double(mic.count) / Double(Audio.sampleRate)
        seconds += length
        busy += took
        if Audio.loudness(reference) >= Self.playing {
            playingSeconds += length
            micEnergy += mic.reduce(0) { $0 + $1 * $1 }
            outEnergy += out.reduce(0) { $0 + $1 * $1 }
        }
        guard seconds >= 1 - 1e-6 else { return nil }
        let share = Int((busy / seconds * 100).rounded())
        let removed =
            playingSeconds > 0 && micEnergy > 0
            ? String(format: "%.0f dB removed while Morse played", 10 * log10(micEnergy / max(outEnergy, 1e-12)))
            : "Morse silent"
        (micEnergy, outEnergy, seconds, busy, playingSeconds) = (0, 0, 0, 0, 0)
        return "\(removed), \(share)% of a core"
    }
}
