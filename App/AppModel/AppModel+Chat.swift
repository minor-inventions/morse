import Foundation
import MorseDo
import MorseShell

/// The chat: clicking the pill with the assistant on opens it into a card. Typed or dictated
/// requests go to the assistant like spoken ones; the conversation above the card is the
/// assistant's history on this Mac (`Chat`).
extension AppModel {
    /// Only a pill click can fall back to hands-free dictation.
    func pillClicked() {
        guard !chatOpen else { return }
        // A coding agent waits: a click on Morse at rest goes to it.
        if pill.model.stage.pill == .idle, !agentsWaiting.isEmpty { return openTopWaitingAgent() }
        if canOpenChat { return openChat() }
        if doing.showsEnding { doing.dismissEnding() }
        handle(.click)
    }

    var canOpenChat: Bool {
        guard AppDefaults.launch.showsPill, !chatOpen, assistant.isOn else { return false }
        if doing.session.phase.isRunning { return !doing.drive }
        return phase == .idle && (!doing.visible || doing.showsEnding)
    }

    /// A Background step mustn't send the next keystrokes to the app it opens.
    /// A direct "open" still brings the app forward unless a reply has begun.
    func opener() -> Opener {
        #if DEBUG || LIVE_TEST
            if liveTestAlone { return Opener(workspace: NothingElse()) }
        #endif
        let workspace = MacWorkspace { [weak self] direct in
            guard let self, chatOpen, !doing.drive else { return true }
            return direct && pill.draft.text.isEmpty && phase != .listening && phase != .working
        }
        return Opener(workspace: workspace)
    }

    func appSearch(_ opener: Opener) -> AppSearch {
        guard localFiles.enabled, ready(.appSearch), let index = library.appIndex else {
            // Turning off a local feature must not redirect app descriptions to the planner.
            return AppSearch(workspace: opener.workspace, askOnMiss: localFiles.hasSetup || ready(.appSearch))
        }
        return AppSearch(workspace: opener.workspace) { [appEmbeddings] request, descriptions in
            try await index.search { try await appEmbeddings.scores(request, descriptions: descriptions) }
        }
    }

    func openChat() {
        guard canOpenChat else { return }
        chatFollowsRun = doing.session.phase.isRunning
        pruneHistory()
        // Before the ending leaves the pill, so the card is there to keep it.
        chatOpen = true
        if doing.showsEnding { doing.dismissEnding() }
        doing.knownApps.refresh()
        AssistantIntent.getReady()
        showPill()
    }

    /// Esc, a click elsewhere, or a request starting.
    func closeChat() {
        guard chatOpen else { return }
        doing.canvas.emphasis = nil
        doing.request?.closeCard()
        chatOpen = false
        chatFollowsRun = false
        // Never leave an invisible mic recording behind the running assistant.
        if phase == .listening, dictation.recordingDraft {
            let handsFree = trigger.isHandsFree
            trigger.reset()
            schedule()
            keyMonitor.catchEscape(false)
            dictation.finish(trimQuiet: handsFree)
        }
        showPill()
    }

    /// The card's Clear: the chat goes, from memory and from the history file; dictations stay.
    func clearChat() {
        doing.resetVisuals()
        diagnostics.clear()
        recent.removeAssistant()
        memoryNote = nil
        if keepHistory && !recent.isPrivate { syncHistoryFiles() }
        showPill()
    }

    func decideSend(_ id: UUID, sending: Bool) {
        guard doing.session.pendingReview?.id == id else { return }
        if !sending { return doing.session.escape() }
        guard doing.takesRequests, pill.draft.text.isEmpty else { return }
        doing.session.approve(id)
    }

    /// The draft remembers which task was running when the user started replying.
    /// Never fall through to a new request on a late send.
    func sendChat(_ text: String, answering: Bool = false) {
        guard assistant.isOn, chatOpen, doing.takesRequests, doing.session.stoppingID == nil else { return }
        // Reserve malformed commands too, even in a correction, review or revision field.
        if Workflows.reserved(text) {
            guard AppDefaults.launch.acceptsInput, !answering, pill.model.revisionDraft == nil,
                pill.draft.destination == .newRequest, !doing.session.phase.isRunning
            else { return pill.tooLate() }
            pill.clearDraft()
            doing.session.dismiss()
            doing.refinement?.cancel()
            doing.canvas.stopTour()
            doing.planner = nil
            let result =
                recent.isPrivate
                ? doing.privateWorkflows.handle(text) : doing.workflows.handle(text, keepHistory: keepHistory)
            switch result {
            case .message(let words):
                if let run = doing.begin(.task, "Workflow", model: self, isLocal: true) {
                    doing.end(.shown(words), run: run)
                }
            case .run(let replay):
                doing.drive = AppDefaults.shared.bool(forKey: DoCoordinator.driveKey)
                chatFollowsRun = true
                doing.start("Run workflow", released: .now, fromChat: true, command: .open, workflow: replay)
            }
            return showPill()
        }
        if let edit = pill.model.revisionDraft {
            recover(edit.recovery, revised: text)
            return
        }
        switch pill.draft.destination {
        case .reply(let id):
            switch doing.session.answerReview(text, to: id) {
            case .handled: break
            case .correction:
                guard let run = doing.session.runningID, doing.reply(text, to: run) else { return pill.tooLate() }
            case .stale:
                guard doing.reply(text, to: id) else { return pill.tooLate() }
            }
            pill.clearDraft()
        case .newRequest:
            guard !doing.session.phase.isRunning else { return pill.tooLate() }
            pill.clearDraft()
            doing.send(text, answering: answering)
        }
        showPill()
    }

    /// One of the answers to Morse's last question, clicked: sent as that answer (with the
    /// conversation, never as a quick command like "open gmail"), while the question is still
    /// within a follow-up's reach. A click after that does nothing but redraw the card without them.
    func answerChat(_ text: String) {
        guard let choices = doing.choices, choices.buttons.contains(text),
            let asked = recent.entries.first(where: { $0.id == choices.entry }),
            Chat.answerable(asked, now: .now)
        else { return showPill() }
        if let look = choices.look {
            doing.look(look)
            return showPill()
        }
        sendChat(text, answering: true)
    }
}
