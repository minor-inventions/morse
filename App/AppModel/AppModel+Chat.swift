import MorseShell

/// The chat: clicking the pill with the assistant on opens it into a card. Typed or dictated
/// requests go to the assistant like spoken ones; the conversation above the card is the
/// assistant's history on this Mac (`Chat`).
extension AppModel {
    /// A click on the pill: opens the card when the assistant could take a request and
    /// nothing else is under way; otherwise it does what it always did (dictation hands-free,
    /// or finishing it).
    func pillClicked() {
        guard !chatOpen else { return }
        // A request that just ended: its line gives way to the chat, where it's kept.
        if doing.showsEnding { doing.dismissEnding() }
        if phase == .idle, !doing.visible, assistant.isOn { return openChat() }
        handle(.click)
    }

    func openChat() {
        let count = recent.entries.count
        recent.prune(now: .now)
        if keepHistory && recent.entries.count < count { saveHistory() }
        chatOpen = true
        showPill()
    }

    /// Esc, a click elsewhere, or a request starting.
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
    /// keyboard is the app's again. Not while a take is under way: the card stays, so a
    /// dictation still lands in it.
    func sendChat(_ text: String, answering: Bool = false) {
        guard doing.takesRequests else { return }
        closeChat()
        pill.clearDraft()
        chatFollowsRun = true
        doing.send(text, answering: answering)
        showPill()
    }

    /// One of the answers to Morse's last question, clicked: sent as that answer (with the
    /// conversation, never as a quick command like "open gmail"), while the question is still
    /// within a follow-up's reach. A click after that does nothing but redraw the card without them.
    func answerChat(_ text: String) {
        guard let choices = doing.choices, choices.answers.contains(text),
            let asked = recent.entries.first(where: { $0.id == choices.entry }),
            Chat.answerable(asked, now: .now)
        else { return showPill() }
        sendChat(text, answering: true)
    }
}
