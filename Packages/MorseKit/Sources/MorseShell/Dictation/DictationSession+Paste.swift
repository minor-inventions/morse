import Foundation
import MorseContext
import MorseCore
import MorseDictation
import MorseModels
import MorseText

/// The text lands: pasted (or copied), listed in Dictation, and maybe kept.
extension DictationSession {
    func paste(
        _ spoken: String, samples: [Float], changes: [Change], job: ReleasedTake, cleanup report: CleanupReport?,
        by model: String?,
        backupSent: Bool, signals: Set<CleanupGate.Signal>, intent: FollowUp.Intent? = nil, original: String? = nil,
        spelling: FollowUp.Spelling? = nil
    ) {
        guard let host else { return }
        // What the popover says after: nothing new, unless cleanup failed. The timings
        // are in the log line below.
        var summary = "Ready. \(howTo)"
        var problem: String?
        job.backup = backupSent
        switch report {
        case .cleaned(let cleanTook, let run):
            // Times and names only: when the model started writing, and
            // whether a backup request went out.
            let firstText = run.firstText.map { "\($0.milliseconds)" } ?? "-"
            let why = signals.sorted().map(\.rawValue).joined(separator: ", ")
            log.info(
                "cleaned up by \(self.cleanup.source?.name ?? "?", privacy: .public) \(model ?? "?", privacy: .public) in \(cleanTook.milliseconds) ms, first text \(firstText, privacy: .public) ms, backup \(String(describing: run.backup), privacy: .public), sent for \(why, privacy: .public)"
            )
        case .notNeeded:
            // The gate's decision, as a name: the text itself is never logged.
            log.info("cleanup skipped: nothing to clean, nothing sent")
        case .failed(.badKey) where !job.matchesCleanup(cleanup): break
        case .failed(let error):
            job.cleanupFailed = true
            // The plain text is pasted either way; say why it wasn't cleaned up.
            if error.needsAttention {
                problem = error.message(provider: cleanup.destination)
            } else {
                summary = error.message(provider: cleanup.destination)
            }
            log.error(
                "cleanup by \(self.cleanup.source?.name ?? "none", privacy: .public) failed: \(String(describing: error), privacy: .public), backup \(backupSent ? "sent" : "not sent", privacy: .public)"
            )
        case nil: break
        }
        // Keep secure input sticky through transcription, even if it ended during cleanup.
        guard isCurrent(job) else { return }
        let trace = job.trace
        // Ordinary drafts follow the recording even when the panel loses focus.
        if let recording = job.chat {
            if job.privacy.refresh(), job.privacy.pastePID == nil {
                job.result = .discarded
                showResult(problem: .privatePasteStopped)
                return
            }
            host.writeDraft(spoken, from: recording)
            trace.finish()
            job.result = .completed
            showResult(status: summary)
            host.dictated()
            let seconds = Double(samples.count) / Double(Audio.sampleRate)
            log.info(
                "\(seconds, format: .fixed(precision: 1))s of speech into the chat; \(trace.summary, privacy: .public)")
            return
        }
        let frontApp = job.front
        let (focus, cursor, field) = FocusedField.destination(includeCursor: !job.privacy.secret)
        _ = job.privacy.check(
            current: FrontApp.current(), passwordField: focus == .password, secureInput: SecureInput.isSecret(front:))
        let passwordField = job.privacy.passwordField
        let target = job.pasteTarget(focus: focus, field: field)
        let delivery = trace.measure("paste") {
            deliver(spoken, job: job, target: target, cursor: cursor, intent: intent, original: original)
        }
        let result = delivery.result
        job.pasteReason = Self.pasteReason(result)
        let text = delivery.text
        if case .failed(.badKey) = report, job.matchesCleanup(cleanup), let provider = cleanup.provider {
            providers.rejectKey(.api(provider))
        }
        switch result {
        case .paste:
            trace.finish()
            job.result = .completed
            if let problem {
                showResult(problem: .cleanup(problem))
            } else {
                // The pill shows the bright mark a moment, so you see it landed.
                showResult(status: summary, landed: true)
            }
        case .copyFailed:
            job.result = .copyFailed
            // Keep ordinary text available in Dictation even if the clipboard refused it.
            showResult(problem: .copyFailed)
        case .copyForLater, .copy(.pasteAppUnknown):
            job.result = .copied
            host.showCopied(text, revision: delivery.revision)
        case .copy(let reason), .discard(let reason):
            if case .discard = result { job.result = .discarded } else { job.result = .copied }
            if reason.fix?.action == .accessibility { host.askForAccessibilityOnce() }
            showResult(problem: reason)
        }
        if case .discard = result { return }
        guard isCurrent(job) else { return }
        let secure = job.privacy.refresh(field: false)
        if secure { forgetPrevious() }
        host.suggestSpelling(secure ? nil : (delivery.spelling ?? spelling))
        host.dictated()  // After the paste, so it adds nothing before it.
        if HistoryRule.mayList(secureInput: secure, passwordField: passwordField) {
            host.listDictation(text, front: frontApp)
        }
        let counted = DailyTotals.Dictation(
            text: spoken, seconds: Audio.speakingSeconds(samples), changes: changes, bundleID: frontApp?.bundleID,
            secureInput: secure, passwordField: passwordField)
        host.countDictation(counted)
        if HistoryRule.mayKeep(historyOn: host.keepHistory, secureInput: secure, passwordField: passwordField) {
            host.saveDictation()
        }
        let seconds = Double(samples.count) / Double(Audio.sampleRate)
        // Names and milliseconds only. "release→paste" ends when ⌘V is sent.
        log.info(
            "\(seconds, format: .fixed(precision: 1))s of speech; \(trace.summary, privacy: .public)")
    }

}

extension DictationSession.ReleasedTake {
    func pasteTarget(focus: FocusedField.Focus, field: FocusedField.Identity?) -> PasteTarget {
        PasteTarget(
            pid: privacy.pastePID, secureInput: privacy.secret, passwordField: privacy.passwordField,
            focus: focus, app: front, fieldChanged: FocusedField.Identity.changed(from: startingField, to: field))
    }
}
