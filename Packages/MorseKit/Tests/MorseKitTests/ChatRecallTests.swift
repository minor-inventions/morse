import Foundation
import Testing

@testable import MorseShell

@Suite("Searching earlier chats")
struct ChatRecallTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(
        "Words match on their start, at every boundary",
        arguments: [
            ("servers", "server", true), ("planning", "planned", true), ("plan", "planning", true),
            ("plan", "plannings", false), ("plan", "play", false), ("abc", "abcd", false), ("ai", "ai", true),
            ("cafe\u{301}s", "caf\u{E9}", true), ("\u{212A}elvin", "Kelvin", true), ("東京都庁舎", "東京都庁", true),
            ("東京", "東京都", false), ("ser\u{AD}vers", "servers", false), ("🚀🚀🚀🚀", "🚀🚀🚀🚀🚀", true),
        ])
    func same(_ a: String, _ b: String, _ match: Bool) {
        #expect(ChatRecall.same(a, b) == match)
        #expect(ChatRecall.same(b, a) == match)
    }

    @Test("Only text that can't hold a match is skipped")
    func screening() {
        var text = "we planned the servers in tokyo"
        #expect(
            ChatRecall.mayContain(["planning", "ai", "lisbon", "to", "東京"], in: &text)
                == [true, false, false, true, true])
        var empty = ""
        #expect(ChatRecall.mayContain(["lisbon"], in: &empty) == [false])
    }

    @Test(
        "Accents, scripts and capitals are found in the question or the answer",
        arguments: ["CAFÉ", "cafe\u{301}", "東京", "Straße", "servers", "AI"])
    func scripts(_ word: String) throws {
        var recent = RecentDictations()
        recent.add("Air travel", app: "", at: now - 12 * 86400, answer: "Tickets, said again.")
        recent.add("Notes", app: "", at: now - 11 * 86400, answer: "The Café in 東京, a STRASSE, one server, AI.")
        recent.add("Café 東京 strasse server ai", app: "", at: now - 10 * 86400, answer: "Yes.")
        let found = try #require(ChatRecall(reading: "<recall>\(word)</recall>")).search(recent.entries, now: now)
        #expect(found.map(\.answer?.first) == ["T", "Y"])
    }

    @Test("A word in the question outranks the same word in the answer")
    func ranking() throws {
        var recent = RecentDictations()
        for i in 0..<6 {
            recent.add("Other", app: "", at: now - Double(20 - i) * 86400, answer: "Lisbon.")
        }
        recent.add("Lisbon", app: "", at: now - 25 * 86400, answer: "Porto.")
        let found = try #require(ChatRecall(reading: "<recall>lisbon porto</recall>")).search(recent.entries, now: now)
        #expect(found.map(\.text) == ["Lisbon"])
    }
}
