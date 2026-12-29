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
        // An idle click always means Dictation. Do not give it another meaning
        // when only Assistant is on. The assistant's session shows in the same pill (`SharedPill`).
        let meeting = meetings.shown
        pill.suspended = !doing.visible && !chatOpen && !dictationEnabled && phase == .idle && meeting == nil
        if blockedBy != nil || chatOpen || doing.visible { clearCopyPreview() }
        pill.model.sendReview = doing.session.pendingReview
        pill.model.hearingReview = doing.answeringReview != nil && doing.mic.recording
        pill.hiddenFromCaptures =
            (copyPreview != nil || meeting != nil || (doing.visible && doing.drive) || pill.model.sendReview != nil)
            && !AppDefaults.snapshotting
        let records = meetings.notes.recording != nil
        if pill.model.recordsMeeting != records { pill.model.recordsMeeting = records }
        let dictationKey = activeKeys.tapKey?.label ?? ""
        pill.key = dictationKey
        pill.model.holdKey = activeKeys.holdKey?.label
        // With the assistant on, a click opens the chat: hovering says so.
        pill.opensChat = assistant.isOn
        let take = dictation.activeTake
        if pill.model.takeID != take {
            pill.model.takeID = take
            if phase == .listening { pill.model.listeningSince = .now }
        }
        let dictationPill = Pill(
            phase, handsFree: trigger.isHandsFree, problem: currentProblem, download: download, hint: hint,
            blockedBy: blockedBy, cleaningWith: dictation.cleaningWith, copied: copyPreview, revision: copiedRevision,
            meeting: meeting)
        // A request sent from the card keeps the chat up while it runs and ends.
        if chatFollowsRun, !doing.visible { chatFollowsRun = false }
        pill.showsChat = chatOpen || chatFollowsRun || pill.model.sendReview != nil
        pill.model.recovery = doing.currentRecovery
        if pill.showsChat {
            pill.chat = Chat.turns(
                history: recent.entries, live: chatFollowsRun || pill.model.sendReview != nil ? doing.live : nil,
                unsaved: doing.request?.unsaved,
                choices: doing.choices, keeping: doing.request?.editedDrawing)
            pill.dictationKey = activeKeys.holdKey?.label ?? dictationKey
        }
        pill.model.memoryNote =
            memoryNote.flatMap { note in
                recent.entries.first(where: \.isAssistant)?.id == note.entry && !doing.session.phase.isRunning
                    ? note : nil
            }
        pill.model.isPrivate = recent.isPrivate
        pill.model.continuing = doing.request?.isRunning == true && doing.request?.kind == .continuing
        if let edit = pill.model.revisionDraft, edit.recovery != pill.model.recovery {
            pill.model.cancelRevision()
        }
        let previous = pill.model.stopControl
        let run = doing.session
        pill.model.stopControl =
            chatOpen
            ? Chat.Stop(
                session: run, drive: doing.drive, route: doing.request?.route,
                hasSteps: doing.live?.steps.isEmpty == false)
            : nil
        if case .stopped = run.phase, let previous, previous.pending, pill.draft.destination == .reply(previous.id) {
            pill.tooLate()
        }
        pill.model.visualStopNotice = doing.stopNotice
        let session = doing.shown
        let progress = chatOpen && session.phase.isRunning ? SharedPill.assist(session).map(Pill.assistant) : nil
        // The question fixture needs idle dictation even if a model finishes loading during capture.
        let snapshotQuestion = AppDefaults.snapshotting && chatFollowsRun && doing.session.choices != nil
        pill.show(
            SharedPill.shown(
                dictation: snapshotQuestion ? .idle : dictationPill, session: session, chatOpen: chatOpen),
            progress: progress,
            replyTo: doing.drive || doing.request?.takesReplies == false ? nil : doing.session.replyID)
        if phase == .listening || doing.hearing, AppDefaults.launch.acceptsInput {
            guard levels == nil else { return }
            levels = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    let loudness: Float
                    if phase == .listening {
                        loudness = dictation.loudness(lastSeconds: 0.05)
                    } else if doing.hearing {
                        loudness = doing.mic.loudness(lastSeconds: 0.05)
                    } else {
                        return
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
