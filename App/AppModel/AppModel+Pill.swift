import AppKit
import MorseCore
import MorsePipeline
import MorseShell
import MorseSpeech

/// The pill at the bottom of the screen.
extension AppModel {
    /// Shows the phase in the pill, and reads the voice level 20 times a second while
    /// listening. Each state reads only its own audio source.
    func showPill() {
        let shown: Pill.Phase =
            switch phase {
            case .loading: .loading
            case .idle: .idle
            case .listening: .listening
            case .working: .working
            case .problem: .problem
            }
        // An idle click always means Dictation. Do not give it another meaning
        // when only Assistant is on.
        pill.suspended = doing.visible || (!dictationEnabled && phase == .idle)
        pill.key = activeKeys.tapKey?.label ?? ""
        pill.show(
            Pill(
                shown, handsFree: trigger.isHandsFree, problem: currentProblem, download: download, hint: hint,
                blockedBy: blockedBy, cleaningWith: cleaningWith))
        if phase == .listening {
            guard levels == nil else { return }
            levels = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    let loudness: Float
                    switch phase {
                    case .listening: loudness = recorder.loudness(lastSeconds: 0.05)
                    default: return
                    }
                    pill.level(Pill.level(loudness))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        } else {
            levels?.cancel()
            levels = nil
        }
    }

    /// The speech model downloading or being made ready, for the pill (`Pill.Download`).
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

    /// Which kind of take just started, for VoiceOver: said only while it's running, so
    /// nothing is heard otherwise.
    func announceStart() {
        let what = "Dictating"
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: what, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
