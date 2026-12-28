import Foundation
import MorseShell

/// What the assistant keeps past one conversation: how long chats stay, the list about the user,
/// and private chats that leave nothing.
extension AppModel {
    static let rememberKey = "rememberAboutYou"
    static let chatAgeKey = "chatHistoryDays"

    /// 30 days unless the user chose dictation's week.
    static var savedChatAge: TimeInterval {
        AppDefaults.shared.integer(forKey: chatAgeKey) == 7
            ? RecentDictations.maxAge : RecentDictations.chatAgeDefault
    }

    var keepsChatsForAWeek: Bool {
        get { recent.chatAge == RecentDictations.maxAge }
        set {
            AppDefaults.shared.set(newValue ? 7 : 30, forKey: Self.chatAgeKey)
            recent.chatAge = Self.savedChatAge
            if keepHistory { saveHistory() }
        }
    }

    /// One history switch covers this too: with history off, nothing new is remembered.
    var remembers: Bool { keepHistory && rememberAboutYou }

    func memory(spoken: Bool) -> AssistantMemory {
        if recent.isPrivate { return AssistantMemory(.privateChat, spoken: spoken) }
        return AssistantMemory(remembers ? .on : .off, about: aboutYou, spoken: spoken)
    }

    /// After the answer is in the chat. The settings may have changed while it was written.
    func remember(_ change: AboutYou.Change, recalled: Int, entry: Int) {
        let done = remembers && !recent.isPrivate ? aboutYou.apply(change) : .init()
        guard !done.isEmpty || recalled > 0 else { return }
        if !done.isEmpty { saveAboutYou() }
        memoryNote = Chat.MemoryNote(entry: entry, change: done, recalled: recalled)
    }

    func undoMemory(_ note: Chat.MemoryNote) {
        guard memoryNote == note, !note.undone, !note.change.isEmpty else { return }
        aboutYou.undo(note.change)
        saveAboutYou()
        memoryNote?.undone = true
        showPill()
    }

    func editMemory(_ id: UUID, to text: String) {
        aboutYou.edit(id, to: text)
        memoryNote = nil
        saveAboutYou()
    }

    func addMemory(_ text: String) -> Bool {
        let done = aboutYou.apply(.init(added: [.init(text: text)]))
        if !done.isEmpty { saveAboutYou() }
        return !done.isEmpty
    }

    func forgetEverything() {
        aboutYou = AboutYou()
        memoryNote = nil
        saveAboutYou()
    }

    func saveAboutYou() {
        do {
            if keepHistory { try aboutYouFile.save(aboutYou) } else { try aboutYouFile.clear() }
        } catch {
            historyUpdateFailures += 1
            log.error("couldn't save memory: \(error.localizedDescription, privacy: .public)")
        }
    }

    func togglePrivateChat() {
        guard !doing.session.phase.isRunning, doing.session.stoppingID == nil else { return }
        doing.resetVisuals()
        doing.choices = nil
        memoryNote = nil
        pill.clearDraft()
        if recent.isPrivate {
            doing.privateWorkflows = .init(privateChat: true)
            recent.endPrivateChat()
        } else {
            privateSince = .now
            recent.startPrivateChat()
        }
        if keepHistory { saveHistory() }
        showPill()
    }

    /// A private chat left alone as long as any conversation lasts is over.
    func endStalePrivateChat() {
        guard recent.isPrivate, !doing.session.phase.isRunning, Chat.isOver(recent.entries, since: privateSince)
        else { return }
        togglePrivateChat()
    }
}
