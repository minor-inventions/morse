import AppKit
import MorseContext
import MorseCore
import MorseInsert
import MorseModels
import MorsePipeline

/// The text lands: pasted (or copied), listed in Dictation, and maybe kept.
extension AppModel {
    /// Posted ⌘V events are asynchronous. Overlapping takes must leave
    /// time for the first read, or the entire restoration window for a secret.
    func waitForClipboard() async {
        guard let ready = clipboardReady else { return }
        try? await Task.sleep(until: ready, clock: .continuous)
        if !Task.isCancelled { clipboardReady = nil }
    }

    func paste(
        _ text: String, seconds: Double, job: ReleasedTake, cleanup report: CleanupReport?, by model: String?,
        backupSent: Bool, signals: Set<CleanupGate.Signal>
    ) {
        // What the popover says after: nothing new, unless cleanup was skipped. The
        // timings are in the log line below.
        var summary = "Ready. \(howTo)"
        var problem: String?
        switch report {
        case .cleaned(let cleanTook, let run):
            // Times and names only: when the model started writing, and
            // whether a backup request went out (docs/adr/0009-fast-cleanup.md).
            let firstText = run.firstText.map { "\($0.milliseconds)" } ?? "-"
            let why = signals.sorted().map(\.rawValue).joined(separator: ", ")
            log.info(
                "cleaned up by \(self.cleanup.source?.name ?? "?", privacy: .public) \(model ?? "?", privacy: .public) in \(cleanTook.milliseconds) ms, first text \(firstText, privacy: .public) ms, backup \(String(describing: run.backup), privacy: .public), sent for \(why, privacy: .public)"
            )
        case .notNeeded:
            summary += ", nothing to clean up"
            // The gate's decision, as a name: the text itself is never logged.
            log.info("cleanup skipped: nothing to clean, nothing sent")
        case .failed(.badKey) where !job.matchesCleanup(cleanup): break
        case .failed(let error):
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
        let frontApp = job.front
        let privatePaste = job.privacy.refresh()
        let passwordField = job.privacy.passwordField
        let target = PasteTarget(pid: job.privacy.pastePID, secureInput: privatePaste, passwordField: passwordField)
        let result = trace.measure("paste") { Inserter.paste(text, target: target) }
        if case .failed(.badKey) = report, job.matchesCleanup(cleanup), let provider = cleanup.provider {
            providers.rejectKey(.api(provider))
        }
        switch result {
        case .paste:
            trace.finish()
            if takes.recording != nil || takes.hasWaiting {
                clipboardReady = .now + (privatePaste ? ClipboardRestore.latest : ClipboardRestore.earliest)
            }
            if let problem {
                showResult(problem: .cleanup(problem))
            } else {
                // The pill shows the bright mark a moment, so you see it landed.
                showResult(status: summary, landed: true)
            }
        case .copy(let reason), .discard(let reason):
            if reason.fix?.action == .accessibility { askForAccessibilityOnce() }
            showResult(problem: reason)
        }
        if case .discard = result { return }
        guard isCurrent(job) else { return }
        let secure = job.privacy.refresh(field: false)
        dictated()  // After the paste, so it adds nothing before it.
        if HistoryRule.mayList(secureInput: secure, passwordField: passwordField) {
            recent.add(text, app: frontApp?.name ?? "", bundleID: frontApp?.bundleID)
        }
        if HistoryRule.mayKeep(historyOn: keepHistory, secureInput: secure, passwordField: passwordField) {
            saveHistory()
        }
        // Names and milliseconds only. "release→paste" ends when ⌘V is sent.
        log.info(
            "\(seconds, format: .fixed(precision: 1))s of speech; \(trace.summary, privacy: .public)")
    }

}
