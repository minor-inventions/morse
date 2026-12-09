import AppKit
import MorseCore
import MorsePipeline
import MorseSpeech

/// The pill at the bottom of the screen.
extension AppModel {
    /// Shows the phase in the pill, and reads the voice level 20 times a second while
    /// listening (from audio already being recorded; nothing is kept).
    func showPill() {
        let shown: Pill.Phase =
            switch phase {
            case .loading: .loading
            case .idle: waitingForMore ? .followUp : .idle
            case .listening: .listening
            case .working: .working
            case .problem: .problem
            case .looking: .looking
            case .answering: .answering
            }
        pill.key = keys.tapKey?.label ?? ""
        pill.asking = (phase == .listening && start.asks) || (phase == .idle && waitingForMore)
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

    /// Which kind of take just started, for VoiceOver: said only while it's running, so
    /// nothing is heard otherwise (ADR 0037).
    func announceStart() {
        let what = start.asks ? "Asking" : "Dictating"
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: what, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// One soft tone when the wake word is heard: there was no key to feel, and the user may
    /// not be looking at the pill. Keys and the end of a question make no sound (ADR 0035, 0037).
    func playWakeTone() {
        guard let tone = NSSound(named: "Tink")?.copy() as? NSSound else { return }
        tone.volume = 0.3
        tone.play()
    }
}
