import Foundation
import MorseAudio
import MorseCore
import MorseDictation

extension DictationSession {
    static func pasteReason(_ decision: PasteTarget.Decision) -> VisualDiagnostics.Code? {
        switch decision {
        case .copy(.pasteNotAllowed): .permissionMissing
        case .copy(.pasteAppChanged): .appChanged
        case .copy(.pasteAppUnknown): .appUnknown
        case .copyForLater: .copyForLater
        default: nil
        }
    }

    /// Build metadata only after processing. A clear during transcription invalidates the take.
    func diagnose(_ recording: Recording) async {
        let job = recording.take
        guard let diagnostics, diagnostics.epoch == job.epoch, !job.privacy.secret,
            job.result != .cancelled
        else { return }
        let peak = await Self.nearFullScale(recording.samples)
        guard diagnostics.epoch == job.epoch else { return }
        let trace = diagnostics.begin(
            chat: job.chat != nil, model: job.speechID,
            feature: job.practice == nil ? .dictation : .practice, started: job.released,
            initial: .audio, checkpoint: false)
        if let levels = recording.levels, levels.zeros > 0, levels.zeros < levels.slices {
            trace.event(.audio, .zeroGap, elapsed: 0)
        }
        if peak { trace.event(.audio, .nearFullScale, elapsed: 0) }
        for span in job.trace.spans {
            guard let stage = VisualDiagnostics.Stage(rawValue: span.name),
                [.context, .transcribe, .cleanup, .paste].contains(stage)
            else { continue }
            trace.event(
                stage, .measured, elapsed: (span.start + span.length).milliseconds,
                spanMS: span.length.milliseconds)
        }
        let elapsed =
            job.trace.total?.milliseconds ?? job.trace.spans.map { ($0.start + $0.length).milliseconds }.max() ?? 0
        if job.backup { trace.event(.cleanup, .backup, elapsed: elapsed) }
        if job.cleanupFailed { trace.event(.cleanup, .failed, elapsed: elapsed) }
        let stage: VisualDiagnostics.Stage
        switch job.result {
        case .interrupted, .digitalSilence, .silence: stage = .audio
        case .noWords, .failed: stage = .transcribe
        case .unavailable: stage = .modelLoad
        default: stage = .paste
        }
        let outcome: VisualDiagnostics.Outcome
        switch job.result {
        case .completed: outcome = job.cleanupFailed ? .degraded : .committed
        case .copied: outcome = .degraded
        case .interrupted: outcome = .interrupted
        case .silence: outcome = .stopped
        default: outcome = .failed
        }
        trace.event(stage, job.result, elapsed: elapsed)
        if let reason = job.pasteReason { trace.event(.paste, reason, elapsed: elapsed) }
        trace.finish(outcome, durationMS: elapsed)
    }

    /// Consecutive full-scale samples suggest clipping. Never retain samples or amplitudes.
    @concurrent static func nearFullScale(_ samples: [Float]) async -> Bool {
        var count = 0
        for sample in samples {
            count = abs(sample) >= 0.999 ? count + 1 : 0
            if count >= 3 { return true }
        }
        return false
    }
}
