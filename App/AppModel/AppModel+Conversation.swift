import AppKit
import MorseAgent
import MorseCore
import MorseTurnTaking

/// The assistant's conversation:
/// a question asked within one breath of the last answer carries the conversation so far.
/// After each answer the follow-up window opens for `FollowUp.window` seconds: the mic stays
/// closed and the assistant's key continues the conversation (call 5). It ends when
/// the window passes, on a closer ("thanks"), a `[[pass]]`, a new front app, a dictation, Esc
/// or a problem. Only counts and reasons go to the log.
extension AppModel {
    /// The question's place in the open conversation, or in a new one.
    func joinConversation() -> Conversation.Turn {
        let now = ProcessInfo.processInfo.systemUptime
        if let why = conversation?.over(at: now) { endConversation(why) }
        var open = conversation ?? Conversation(at: now)
        let turn = open.beginTurn()
        conversation = open
        return turn
    }

    /// The answer played to the end: listen for more.
    func openWindow() {
        guard conversation != nil else { return }
        closeWindow()
        if guidance.pinned { return showGuidance() }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        showPill()
        let opened = ProcessInfo.processInfo.systemUptime
        followUp = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled, phase == .idle || phase == .problem else { return }
                let now = ProcessInfo.processInfo.systemUptime
                // The user moved on to another app.
                if NSWorkspace.shared.frontmostApplication?.processIdentifier != front {
                    return endConversation(.frontApp)
                }
                if now - opened >= FollowUp.window { return endConversation(.windowPassed) }
            }
        }
    }

    /// The window is over, but not the conversation: a question is being asked.
    func closeWindow() {
        followUp?.cancel()
        followUp = nil
    }

    /// A short turn about the conversation itself: "thanks" ends it, "mm-hmm" isn't a
    /// question. True when the turn was handled here and nothing is asked.
    func handledInConversation(_ question: String) -> Bool {
        guard let open = conversation, open.exchangeCount > 0, let kind = Closers.kind(question) else { return false }
        phase = .idle
        switch kind {
        case .closer:
            endConversation(.closer)
            status = "Ready. \(howTo)"
        case .backchannel:
            // A kind only.
            log.info("conversation: backchannel, nothing asked")
            openWindow()
        }
        return true
    }

    /// Answers stopped by the key keep the conversation and what's on the
    /// board; the question that follows joins it.
    var keepsPictures: Bool { conversation != nil }

    /// Over: forgotten, and the board and page leave as they would after a lone answer.
    func endConversation(_ why: Conversation.End) {
        closeWindow()
        resetGuidance()
        guard let open = conversation else { return }
        conversation = nil
        board?.release()
        page?.release()
        // A reason and a count only.
        log.info(
            "conversation: ended (\(why.rawValue, privacy: .public)) after \(open.exchangeCount, privacy: .public) exchanges"
        )
    }
}
