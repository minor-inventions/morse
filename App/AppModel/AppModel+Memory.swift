import Foundation
import MorseShell

/// What the assistant keeps past one conversation: how long chats stay, the list about the user,
/// and private chats that leave nothing.
extension AppModel {
    static let rememberKey = "rememberAboutYou"

    var keepsChatsForAWeek: Bool {
        get { history.keepsChatsForAWeek }
        set { history.keepsChatsForAWeek = newValue }
    }

    /// One history switch covers this too: with history off, nothing new is remembered.
    var remembers: Bool { keepHistory && rememberAboutYou }

    func memory(spoken: Bool) -> AssistantMemory {
        if recent.isPrivate { return AssistantMemory(.privateChat, spoken: spoken) }
        return AssistantMemory(remembers ? .on : .off, about: aboutYou, spoken: spoken)
    }

    /// After the answer is in the chat. The settings may have changed while it was written.
    func remember(_ change: AboutYou.Change, recalled: Int, entry: Int) {
        let done = remembers && !recent.isPrivate ? history.aboutYou.apply(change) : .init()
        guard !done.isEmpty || recalled > 0 else { return }
        if !done.isEmpty { history.saveMemory() }
        memoryNote = Chat.MemoryNote(entry: entry, change: done, recalled: recalled)
    }

    func undoMemory(_ note: Chat.MemoryNote) {
        guard memoryNote == note, !note.undone, !note.change.isEmpty else { return }
        history.aboutYou.undo(note.change)
        history.saveMemory()
        memoryNote?.undone = true
        showPill()
    }

    func editMemory(_ id: UUID, to text: String) {
        history.aboutYou.edit(id, to: text)
        memoryNote = nil
        history.saveMemory()
    }

    func addMemory(_ text: String) -> Bool {
        let done = history.aboutYou.apply(.init(added: [.init(text: text)]))
        if !done.isEmpty { history.saveMemory() }
        return !done.isEmpty
    }

    func forgetEverything() {
        history.aboutYou = AboutYou()
        memoryNote = nil
        history.saveMemory()
    }

    func togglePrivateChat() {
        guard !doing.session.phase.isRunning, doing.session.stoppingID == nil else { return }
        doing.resetVisuals()
        doing.choices = nil
        memoryNote = nil
        pill.clearDraft()
        if !recent.isPrivate { privateSince = .now }
        history.togglePrivateChat()
        showPill()
    }

    /// A private chat left alone as long as any conversation lasts is over.
    func endStalePrivateChat() {
        guard recent.isPrivate, !doing.session.phase.isRunning, Chat.isOver(recent.entries, since: privateSince)
        else { return }
        togglePrivateChat()
    }
}
