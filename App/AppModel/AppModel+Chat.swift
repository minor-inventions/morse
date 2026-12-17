import MorseShell

/// The chat: clicking the pill with the assistant on opens it into a card. Typed or dictated
/// requests go to the assistant like spoken ones; the conversation above the card is the
/// assistant's history on this Mac (`Chat`).
extension AppModel {
    /// A click on the pill: opens the card when the assistant could take a request and
    /// nothing else is under way; otherwise it does what it always did (dictation hands-free,
    /// finishing it, stopping an answer).
    func pillClicked() {
        guard !chatOpen else { return }
        // A request that just ended: its line gives way to the chat, where it's kept.
        if doing.showsEnding { doing.dismissEnding() }
        if phase == .idle, !doing.visible, activeAnswer == nil, assistant.isOn { return openChat() }
        handle(.click)
    }

    func openChat() {
        chatOpen = true
        showPill()
    }

    /// Esc, the card's Esc button, a click elsewhere, or a request starting.
    func closeChat() {
        guard chatOpen else { return }
        chatOpen = false
        showPill()
    }

    /// The card's Clear: the chat goes, from memory and from the history file; dictations stay.
    func clearChat() {
        recent.removeAssistant()
        if keepHistory { saveHistory() }
        log.info("chat cleared")
        showPill()
    }

    /// Return in the card: the request goes to the assistant, and the card closes so the
    /// keyboard is the app's again.
    func sendChat(_ text: String) {
        closeChat()
        pill.clearDraft()
        chatFollowsRun = true
        doing.send(text)
        showPill()
    }
}
