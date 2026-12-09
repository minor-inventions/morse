import AppKit
import MorseCore
import MorseSpeech

/// The pill at the bottom of the screen.
extension AppModel {
    /// Shows the phase in the pill, and reads the voice level 20 times a second while
    /// listening (from audio already being recorded; nothing is kept).
    func showPill() {
        let shown: Pill.Phase =
            switch phase {
            case .loading: .loading
            case .idle: .idle
            case .listening: .listening
            case .working: .working
            case .problem: .problem
            case .looking: .looking
            case .answering: .answering
            }
        pill.key = keys.tapKey?.label ?? ""
        pill.show(
            Pill(
                shown, handsFree: trigger.isHandsFree, problem: currentProblem, download: download, hint: hint,
                blockedBy: blockedBy, cleaningWith: cleaningWith))
        if phase == .listening, levels == nil {
            let recorder = recorder
            levels = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    pill.level(Pill.level(recorder.loudness(lastSeconds: 0.05)))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        } else if phase != .listening {
            levels?.cancel()
            levels = nil
        }
    }

    /// The first-time download, for the pill: nil when the model is already on the Mac.
    var download: Pill.Download? { Pill.Download(loading: speechModels.loading) }

    /// Shows download progress in the pill as it changes.
    func watchDownload() {
        withObservationTracking {
            _ = speechModels.loading
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.showPill()
                self?.watchDownload()
            }
        }
    }
}
