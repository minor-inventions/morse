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
        if doing.session.phase.isRunning, !doing.drive {
            chatFollowsRun = true
            return openChat()
        }
        // A request that just ended: its line gives way to the chat, where it's kept.
        if doing.showsEnding { doing.dismissEnding() }
        if phase == .idle, !doing.visible, assistant.isOn { return openChat() }
        handle(.click)
    }

    func openChat() {
        pruneHistory()
        chatOpen = true
        showPill()
    }

    /// Esc, a click elsewhere, or a request starting.
    func closeChat() {
        guard chatOpen else { return }
        chatOpen = false
        chatFollowsRun = false
        showPill()
    }

    /// The card's Clear: the chat goes, from memory and from the history file; dictations stay.
    func clearChat() {
        recent.removeAssistant()
        if keepHistory { saveHistory() }
        showPill()
    }

    /// The draft remembers which task was running when the user started replying.
    /// Never fall through to a new request on a late send.
    func sendChat(_ text: String, answering: Bool = false) {
        guard chatOpen, doing.takesRequests else { return }
        switch pill.draftDestination {
        case .reply(let id):
            guard doing.reply(text, to: id) else { return pill.tooLate() }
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
        guard let choices = doing.choices, choices.answers.contains(text),
            let asked = recent.entries.first(where: { $0.id == choices.entry }),
            Chat.answerable(asked, now: .now)
        else { return showPill() }
        sendChat(text, answering: true)
    }
}
