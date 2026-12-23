import Foundation
import Testing

@testable import MorseShell

@Suite("How long chats stay, and private chats")
struct ChatRetentionTests {
    let nine = Date(timeIntervalSince1970: 1_800_000_000)
    private let folder = TestFolder()
    private var file: HistoryFile { HistoryFile(url: folder.url.appendingPathComponent("Morse/history.json")) }

    private func both() -> RecentDictations {
        var recent = RecentDictations()
        recent.add("Dictated", app: "Notes", at: nine)
        recent.add("Asked", app: "", at: nine, answer: "Answered")
        return recent
    }

    @Test("Dictations go after 7 days, chats after 30, or 7 when the user chose that")
    func ages() {
        var recent = both()
        recent.prune(now: nine + RecentDictations.maxAge + 1)
        #expect(recent.entries.map(\.text) == ["Asked"])
        #expect(recent.nextExpiry == nine + RecentDictations.chatAgeDefault + 1)
        recent.prune(now: nine + RecentDictations.chatAgeDefault + 1)
        #expect(recent.entries.isEmpty)

        var short = both()
        short.chatAge = RecentDictations.maxAge
        short.prune(now: nine + RecentDictations.maxAge + 1)
        #expect(short.entries.isEmpty)
    }

    @Test("Many dictations don't push chats out")
    func separateLimits() {
        var recent = both()
        for _ in 0...RecentDictations.limit { recent.add("Hi", app: "", at: nine + 1) }
        #expect(recent.entries.count { $0.isAssistant } == 1)
        #expect(recent.entries.count { !$0.isAssistant } == RecentDictations.limit)
    }

    @Test("A private chat never reaches the disk, and the normal chat comes back after it")
    func privateChat() throws {
        var recent = both()
        recent.startPrivateChat()
        #expect(recent.entries.map(\.text) == ["Dictated"])
        recent.add("Secret question", app: "", at: nine + 1, answer: "Secret answer")
        recent.add("Dictated later", app: "Notes", at: nine + 2)
        try file.save(recent, now: nine + 3)
        #expect(try !String(contentsOf: file.url, encoding: .utf8).contains("Secret"))
        #expect(Set(file.load(now: nine + 3).entries.map(\.text)) == ["Dictated", "Asked", "Dictated later"])
        recent.endPrivateChat(now: nine + 3)
        #expect(!recent.isPrivate)
        #expect(Set(recent.entries.map(\.text)) == ["Dictated", "Asked", "Dictated later"])
    }

    @Test("Clearing a private chat leaves the normal one. Clearing all history takes both")
    func clearing() {
        var recent = both()
        recent.startPrivateChat()
        recent.add("Secret question", app: "", at: nine + 1, answer: "Secret answer")
        recent.removeAssistant()
        #expect(recent.saved.map(\.text).contains("Asked"))
        recent.removeAll()
        recent.endPrivateChat(now: nine + 1)
        #expect(recent.entries.isEmpty)
    }

    @Test("The set-aside chat still expires on time")
    func expiresWhilePrivate() {
        var recent = both()
        recent.startPrivateChat()
        recent.prune(now: nine + RecentDictations.chatAgeDefault + 1)
        #expect(recent.saved.isEmpty)
    }

    @Test("A private chat is over after as long as any conversation lasts")
    func over() {
        #expect(!Chat.isOver([], since: nine, now: nine + 60))
        #expect(Chat.isOver([], since: nine, now: nine + Chat.threadGap + 1))
        let entries = both().entries
        #expect(!Chat.isOver(entries, since: nine - Chat.threadGap, now: nine + 60))
    }
}
