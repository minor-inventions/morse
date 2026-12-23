import Foundation
import Testing

@testable import MorseShell

@Suite struct RequestExportTests {
    private let folder = TestFolder()

    @Test func exportsOnlyReviewedFields() throws {
        var history = RecentDictations()
        history.add("private dictation", app: "private editor")
        history.add("excluded prompt", app: "", answer: "private reply")
        let route = RequestRoute(AssistantIntent.clarify, context: .drawing, fromChat: false)
        history.add(
            "Review my screen\nplease", app: "private client", bundleID: "private.bundle",
            answer: "private answer", steps: ["private step"], fullTyping: [0: "private payload"],
            corrections: [.init("private correction", afterSteps: 1)], requestRoute: route)
        var items = RequestExport.available(in: history)
        #expect(items.count == 2)
        let first = try #require(items.first)
        items[0].feedback = .review
        let export = try #require(RequestExport(items, selected: [first.id]))
        let data = try export.data()
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["format"] as? String == "morse-requests-v1")
        let rows = try #require(object["requests"] as? [[String: Any]])
        #expect(rows.count == 1)
        let row = try #require(rows.first)
        #expect(Set(row.keys) == ["id", "request", "decision", "feedback"])
        #expect(row["request"] as? String == "Review my screen\nplease")
        #expect(row["feedback"] as? String == "Wanted a screen review")
        #expect(
            row["decision"] as? [String: String] == ["route": "clarify", "context": "drawing", "source": "shortcut"])
        #expect(!String(decoding: data, as: UTF8.self).contains("private"))
        #expect(RequestExport(items, selected: []) == nil)
        let url = folder.url.appendingPathComponent(export.fileName)
        try export.save(to: url)
        #expect(try Data(contentsOf: url) == data)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
    }

    @Test func overlapRetentionAndLegacyHistory() throws {
        var history = RecentDictations()
        let now = Date.now
        history.add("Old question", app: "", at: now - 100, answer: "Response")
        history.add(
            "New question", app: "", at: now, answer: "Response",
            requestRoute: .init(.guide, context: .fresh, fromChat: true))
        let before = RequestExport.available(in: history)
        let file = HistoryFile(url: folder.url.appendingPathComponent("history.json"))
        try file.save(history)
        var restored = file.load()
        restored.add("Another question", app: "", answer: "Response")
        let after = RequestExport.available(in: restored)
        #expect(after.dropFirst().map(\.id) == before.map(\.id))
        #expect(after.last?.decision == nil)
        #expect(after[1].decision?.source == "chat")
        #expect(RequestExport.available(in: restored, now: now + RecentDictations.chatAgeDefault + 60).isEmpty)
        restored.startPrivateChat()
        restored.add("Private question", app: "", answer: "Response")
        #expect(RequestExport.available(in: restored).isEmpty)
        restored.endPrivateChat()
        restored.removeAssistant()
        #expect(RequestExport.available(in: restored).isEmpty)
    }
}
