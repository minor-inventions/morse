import AppKit
import MorseCore
import MorseDictation
import MorseShell
import MorseSpeech

/// The pill, at the bottom of the screen or in the notch.
extension AppModel {
    /// Shows the phase in the pill, and reads the voice level 20 times a second while
    /// listening. Each state reads only its own audio source.
    func showPill() {
        guard AppDefaults.launch.showsPill else { return }
        let meeting = meetings.shown
        pill.suspended = !dictationEnabled && phase == .idle && meeting == nil
        if blockedBy != nil { clearCopyPreview() }
        pill.hiddenFromCaptures = (copyPreview != nil || meeting != nil) && !AppDefaults.snapshotting
        let records = meetings.notes.recording != nil
        if pill.model.recordsMeeting != records { pill.model.recordsMeeting = records }
        let dictationKey = activeKeys.tapKey?.label ?? ""
        pill.key = dictationKey
        pill.model.holdKey = activeKeys.holdKey?.label
        let take = dictation.activeTake
        if pill.model.takeID != take {
            pill.model.takeID = take
            if phase == .listening { pill.model.listeningSince = .now }
        }
        pill.show(
            Pill(
                phase, handsFree: trigger.isHandsFree, problem: currentProblem, download: download, hint: hint,
                blockedBy: blockedBy, cleaningWith: dictation.cleaningWith, copied: copyPreview,
                revision: copiedRevision, meeting: meeting))
        if phase == .listening, AppDefaults.launch.acceptsInput {
            guard levels == nil else { return }
            levels = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self, phase == .listening else { return }
                    pill.level(Pill.level(dictation.loudness(lastSeconds: 0.05)))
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
