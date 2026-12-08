import AppKit
import Carbon
import MorseCore
import MorseInsert
import MorseModels
import MorsePipeline

/// The text lands: pasted (or copied), listed on Home, and maybe kept.
extension AppModel {
    func paste(
        _ text: String, seconds: Double, took: Duration, cleanup report: CleanupReport?, by model: String?,
        backupSent: Bool, signals: Set<CleanupGate.Signal>
    )
        async
    {
        // A password, or anything said under secure input: marked concealed on the
        // clipboard, and not kept for the paste-last key, the list or history.
        let secure = secureInput || IsSecureEventInputEnabled()
        let secret = secure || passwordField
        lastText = secret ? nil : text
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
                "cleaned up by \(self.cleanup.provider?.id ?? "?", privacy: .public) \(model ?? "?", privacy: .public) in \(cleanTook.milliseconds) ms, first text \(firstText, privacy: .public) ms, backup \(String(describing: run.backup), privacy: .public), sent for \(why, privacy: .public)"
            )
        case .notNeeded:
            summary += ", nothing to clean up"
            // The gate's decision, as a name: the text itself is never logged.
            log.info("cleanup skipped: nothing to clean, nothing sent")
        case .failed(let error):
            // The plain text is pasted either way; say why it wasn't cleaned up.
            if error.needsAttention {
                problem = error.message(provider: cleanup.destination)
            } else {
                summary = error.message(provider: cleanup.destination)
            }
            log.error(
                "cleanup by \(self.cleanup.provider?.id ?? "none", privacy: .public) failed: \(String(describing: error), privacy: .public), backup \(backupSent ? "sent" : "not sent", privacy: .public)"
            )
        case nil: break
        }
        if Inserter.isAllowed(prompt: false) {
            trace.measure("paste") { Inserter.paste(text, concealed: secret) }
            trace.finish()
            if let problem {
                fail(.cleanup(problem))
            } else {
                phase = .idle
                status = summary
            }
        } else {
            Inserter.copy(text, concealed: secret)
            askForAccessibilityOnce()
            fail(.pasteNotAllowed)
        }
        dictated()  // After the paste, so it adds nothing before it.
        if HistoryRule.mayList(secureInput: secure, passwordField: passwordField) {
            recent.add(text, app: frontName, bundleID: frontBundleID)
        }
        if HistoryRule.mayKeep(historyOn: keepHistory, secureInput: secure, passwordField: passwordField) {
            saveHistory()
        }
        // Names and milliseconds only. "release→paste" ends when ⌘V is sent.
        log.info(
            "\(seconds, format: .fixed(precision: 1))s of speech; \(self.trace.summary, privacy: .public)")
    }

    /// The paste-last key: the last dictation again, from memory (`lastText`), for
    /// when it landed in the wrong window. Not while listening or working.
    func pasteLast() {
        guard phase != .listening, phase != .working, let text = lastText else { return NSSound.beep() }
        if Inserter.isAllowed(prompt: false) {
            Inserter.paste(text)
            log.info("pasted the last dictation again")
        } else {
            Inserter.copy(text)
            askForAccessibilityOnce()
            fail(.pasteNotAllowed)
        }
    }
}
