import AppKit
import MorseAudio
import MorseContext
import MorseDictation
import MorseShell

/// The Mac end of a dictation. The session owns the take from mic start through delivery.
extension AppModel: DictationHost {
    func listen(front: FrontApp?) {
        guard dictationEnabled else { return trigger.reset() }
        guard speechModels.engine != nil else {
            diagnostics.signal(.dictation, .modelLoad, .unavailable)
            status = "Still getting ready. Try again in a moment."
            return trigger.reset()
        }
        guard phase == .idle || phase == .problem || phase == .working,
            dictation.listen(
                front: front, practice: setupDraft != nil && MainWindow.window?.isKeyWindow == true ? setupDraft : nil)
        else { return trigger.reset() }
    }

    func beginDictation() -> Chat.Draft.Recording? {
        let destination = chatOpen ? pill.draft.recording(during: doing.session.replyID) : nil
        if chatOpen { doing.canvas.stopTour() }
        return destination
    }

    func dictationSource() -> (any AudioSource)? {
        // The take has the mic, so a task on screen ends here. A press that's refused leaves it alone.
        if doing.visible && !chatOpen { doing.yield() }
        announceStart()
        #if DEBUG || LIVE_TEST
            return liveTestAudio.dictationSource()
        #else
            return nil
        #endif
    }

    func resetDictationKeys() {
        trigger.reset()
        timer?.cancel()
        keyMonitor.catchEscape(false)
    }

    func writeDraft(_ text: String, from recording: Chat.Draft.Recording) {
        pill.write(text, from: recording)
    }

    func listDictation(_ text: String, front: FrontApp?) {
        history.recent.add(text, app: front?.name ?? "", bundleID: front?.bundleID)
    }

    func countDictation(_ count: DailyTotals.Dictation) {
        history.totals.add(count)
    }

    func saveDictation() {
        history.saveDictation()
    }

    func suggestSpelling(_ spelling: FollowUp.Spelling?) {
        suggestedSpelling = spelling
    }

    func showCopied(_ text: String, revision: Bool) {
        clearCopyPreview()
        copyPreview = text
        copiedRevision = revision
        showResult(problem: nil, status: "Ready. \(howTo)", landed: false)
        let message =
            revision
            ? "Revision copied. Select the original and press Command V."
            : "Dictation copied to the clipboard. Press Command V to paste."
        AccessibilityNotification.Announcement(message).post()
        copyExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            clearCopyPreview()
            showPill()
        }
    }

    func clearCopyPreview() {
        copyExpiry?.cancel()
        copyExpiry = nil
        copyPreview = nil
    }

    func showResult(problem: Problem?, status: String, landed: Bool) {
        if let problem { return fail(problem) }
        if landed { pill.landed() }
        phase = .idle
        self.status = status
    }
}
