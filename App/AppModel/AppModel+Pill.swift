import AppKit
import MorseCore
import MorsePipeline
import MorseShell
import MorseSpeech

/// The pill at the bottom of the screen.
extension AppModel {
    /// Shows the phase in the pill, and reads the voice level 20 times a second while
    /// listening or speaking. Each state reads only its own audio source.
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
        // An idle click always means Dictation. Do not give it another meaning
        // when only Assistant is on. Keep the meter and Stop for active questions.
        // The assistant's session shows in the same pill (`SharedPill`).
        pill.suspended = !doing.visible && !chatOpen && !dictationEnabled && phase == .idle
        pill.hiddenFromCaptures = doing.visible && doing.drive && !AppDefaults.snapshotting
        let dictationKey = listeningKeys.dictation.tapKey?.label ?? ""
        pill.key = dictationKey
        // With the assistant on, a click opens the chat: hovering says so.
        pill.opensChat = assistant.isOn
        pill.asking = phase == .listening && start.asks
        let dictation = Pill(
            shown, handsFree: trigger.isHandsFree, problem: currentProblem, download: download, hint: hint,
            blockedBy: blockedBy, cleaningWith: cleaningWith)
        // A request sent from the card keeps the chat up while it runs and ends.
        if chatFollowsRun, !doing.visible { chatFollowsRun = false }
        pill.showsChat = chatOpen || chatFollowsRun
        pill.backdrop = AppDefaults.shared.bool(forKey: Self.chatBackdropKey)
        if pill.showsChat {
            pill.chat = Chat.turns(history: recent.entries, live: chatFollowsRun ? doing.live : nil)
            pill.dictationKey = listeningKeys.dictation.holdKey?.label ?? dictationKey
        }
        pill.show(SharedPill.shown(dictation: dictation, session: doing.shown, chatOpen: chatOpen))
        if phase == .listening || phase == .answering {
            guard levels == nil else { return }
            levels = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    let loudness: Float
                    switch phase {
                    case .listening: loudness = recorder.loudness(lastSeconds: 0.05)
                    case .answering: loudness = speaker?.playbackLoudness ?? 0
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
    /// nothing is heard otherwise.
    func announceStart() {
        let what = start.asks ? "Asking" : "Dictating"
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: what, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
