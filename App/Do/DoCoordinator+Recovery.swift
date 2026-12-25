import Foundation
import MorseContext
import MorseShell

extension DoCoordinator {
    var currentRecovery: Chat.Recovery? {
        guard let model, let recovery = request?.recovery, let entry = recoverable(recovery, in: model),
            recovery.matches(entry, generation: model.assistant.selectionRevision)
        else { return nil }
        if case .edit(let revision, _) = recovery.kind, editableRevision != revision { return nil }
        return recovery
    }

    /// A failed edit belongs to its drawing, even when questions about the drawing came after it.
    func recoverable(_ recovery: Chat.Recovery, in model: AppModel) -> RecentDictations.Entry? {
        if case .edit = recovery.kind { return Chat.drawing(in: model.recent.entries)?.entry }
        return model.recent.entries.first(where: \.isAssistant)
    }

    func resumeText(_ recovery: Chat.Recovery, item: RecentDictations.Entry, model: AppModel) {
        guard let planner, let run = begin(.continuing, "Continue", model: model) else { return }
        drive = false
        model.chatFollowsRun = true
        session.answer("Continue") { [weak self, weak model] in
            guard let self, let model, currentRecovery == recovery, VisualSession.maySend(),
                let tail = await recovery.continuation(
                    item, generation: model.assistant.selectionRevision, planner: planner),
                !Task.isCancelled, currentRecovery == recovery,
                model.recent.completeReply(item, tail: tail)
            else {
                if !Task.isCancelled {
                    model?.pill.model.recoveryNotice = "Couldn’t continue. Your reply is still here."
                }
                return "Couldn’t continue the reply."
            }
            end(.finished(tail), run: run)
            if model.keepHistory { model.saveHistory() }
            return tail
        }
    }
}

extension AppModel {
    func recover(_ recovery: Chat.Recovery, revised: String? = nil) {
        let card = pill.model
        guard AppDefaults.launch.acceptsInput, chatOpen, doing.takesRequests, !doing.session.phase.isRunning,
            card.stage.pill == .chat(.ready), card.recovery == recovery,
            (card.revisionDraft == nil) == (revised == nil)
        else { return }
        guard doing.currentRecovery == recovery, let item = doing.recoverable(recovery, in: self) else {
            showPill()
            return
        }
        card.recoveryNotice = nil
        if recovery.kind == .sent {
            card.recoveryNotice = "Check Sent in Mail before trying again."
            MailSent.open()
            return
        }
        if let refused = doing.ready(self, computer: false) {
            card.recoveryNotice = refused.line
            return
        }
        guard let planner = doing.planner else { return }
        switch recovery.kind {
        case .reply:
            doing.resumeText(recovery, item: item, model: self)
        case .edit(let revision, let request):
            guard item.visual?.provider == planner.provider, item.visual?.model == planner.model else {
                card.recoveryNotice = "Use the original model to edit this drawing."
                return
            }
            // An edited prompt stays on the drawing path even if it looks like a Mac command.
            chatFollowsRun = true
            if !doing.startVisual(revised ?? request, fromChat: true, model: self, planner: planner, retry: revision) {
                card.recoveryNotice = "The drawing changed. Start a new edit."
            }
        case .sent: return
        }
    }
}
