import Foundation

#if os(iOS)
    import MorseCompanion
#endif

/// Measure trailing quiet in captured audio, so a stalled input or recognizer
/// never counts as a pause. A pause ends the mic. Only a final result can run.
struct SpeechTurn {
    enum Event: Equatable { case wait, finish, submit(String), discard }
    private enum Stage { case listening, finishing, ended }
    private var stage = Stage.listening
    private var partial = ""
    private var quiet: Double = 0
    private var floor: Float = 0.001

    mutating func audio(rms: Float, seconds: Double) -> Event {
        guard stage == .listening, seconds > 0, rms.isFinite else { return .wait }
        // Follow quieter background levels quickly, and adapt slowly to steady noise.
        let rate: Float = rms < floor ? 0.25 : 0.025
        floor += (min(rms, floor * 2) - floor) * rate
        guard !partial.isEmpty else { return .wait }
        if rms > max(0.003, floor * 2.5) {
            quiet = 0
        } else {
            quiet += seconds
        }
        return quiet >= 1.1 ? finish() : .wait
    }

    mutating func finish() -> Event {
        guard stage == .listening else { return .wait }
        stage = .finishing
        return .finish
    }

    mutating func transcription(_ words: String?, final: Bool, failed: Bool) -> Event {
        guard stage != .ended else { return .wait }
        let text = words?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if failed || final {
            stage = .ended
            return failed || text.isEmpty ? .discard : .submit(text)
        }
        if text != partial {
            partial = text
            quiet = 0
        }
        return .wait
    }
}

/// Keep short peaks visible between display updates, independent of the audio buffer size.
struct VoiceMeter {
    private var elapsed = 0.0
    private var peak: Float = 0
    private var levels = VoiceLevels()
    private var windows = 0
    private var lastSent = VoiceLevels()

    mutating func sample(rms: Float, seconds: Double) -> (levels: VoiceLevels, publish: Bool)? {
        guard rms.isFinite, rms >= 0, seconds.isFinite, seconds > 0 else { return nil }
        peak = max(peak, rms)
        elapsed += seconds
        guard elapsed >= 0.1 else { return nil }
        elapsed.formTruncatingRemainder(dividingBy: 0.1)
        // Compress roughly -54...-14 dBFS so quiet speech still registers.
        let level = (20 * log10(max(peak, 0.0001)) + 54) / 4
        levels = VoiceLevels(first: levels.middle, middle: levels.last, last: UInt8(min(10, max(0, level.rounded()))))
        peak = 0
        windows += 1
        // The app can draw each window. Send ActivityKit a changed triplet at most once per three.
        let publish = windows == 3 && levels != lastSent
        if windows == 3 { windows = 0 }
        if publish { lastSent = levels }
        return (levels, publish)
    }
}
