import Foundation
import MorseCore
import Testing

@testable import MorseShell

/// The chat above the card, and what a follow-up carries: both from the assistant's history.
@Suite struct ChatTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// Tuesday 16 December 2026, 15:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_797_433_200)

    private func history(_ build: (inout RecentDictations) -> Void) -> [RecentDictations.Entry] {
        var recent = RecentDictations()
        build(&recent)
        return recent.entries
    }

    @Test(
        "The chat shows requests, steps and replies oldest first, with a label where the day changes, and no dictations"
    )
    func lines() {
        let entries = history { recent in
            recent.add(
                "What's on my calendar tomorrow?", app: "Calendar", at: now - 86_400, answer: "Two meetings.",
                steps: ["Opening Calendar"])
            recent.add("hello there", app: "Notes", at: now - 600)
            recent.add(
                "Reply to Priya and say Wednesday works", app: "Chrome", at: now - 60, answer: "Sent.",
                steps: ["Opening mail.google.com", "Typing “Wednesday works”"])
        }
        let lines = Chat.lines(history: entries, now: now, calendar: calendar)
        #expect(lines.map(\.kind) == [.day, .you, .step, .morse, .day, .you, .step, .step, .morse])
        #expect(
            lines.map(\.text) == [
                "Yesterday", "What's on my calendar tomorrow?", "Opening Calendar", "Two meetings.", "Today",
                "Reply to Priya and say Wednesday works", "Opening mail.google.com", "Typing “Wednesday works”",
                "Sent.",
            ])
        #expect(Set(lines.map(\.id)).count == lines.count)
    }

    @Test("An empty history is an empty chat; only the newest exchanges show")
    func limits() {
        #expect(Chat.lines(history: [], now: now).isEmpty)
        let many = history { recent in
            for minute in 0..<30 {
                recent.add("r\(minute)", app: "", at: now - Double(1800 - minute * 60), answer: "ok", steps: [])
            }
        }
        let you = Chat.lines(history: many, now: now, calendar: calendar).filter { $0.kind == .you }
        #expect(you.count == Chat.shown)
        #expect(you.last?.text == "r29")
    }

    @Test("A request soon after others carries them and Morse's replies, oldest first; never steps")
    func followUp() {
        let entries = history { recent in
            recent.add(
                "open gmail", app: "", at: now - 3000, answer: "Opened Gmail.", steps: ["Opening mail.google.com"])
            recent.add("find Priya's email", app: "", at: now - 400, answer: "Found it.", steps: ["Clicking"])
            recent.add("what is this", app: "", at: now - 200, answer: "A question to Ask, not a request.")
            recent.add("reply Wednesday works", app: "", at: now - 120, answer: "", steps: ["Typing"])
        }
        let task = Chat.task("now send it", history: entries, now: now)
        #expect(
            task == """
                Earlier in this conversation, oldest first:
                - The user asked: find Priya's email
                  You replied: Found it.
                - The user asked: reply Wednesday works
                Now the user asks: now send it
                """)
        #expect(!task.contains("Clicking"))
    }

    @Test("Clearing the chat drops what was said to the assistant and keeps the dictations")
    func clear() {
        var recent = RecentDictations()
        recent.add("hello there", app: "Notes", at: now - 600)
        recent.add("open gmail", app: "", at: now - 60, answer: "Opened Gmail.", steps: ["Opening mail.google.com"])
        recent.removeAssistant()
        #expect(recent.entries.map(\.text) == ["hello there"])
        #expect(Chat.lines(history: recent.entries, now: now).isEmpty)
    }

    @Test("A request long after the last one goes alone")
    func fresh() {
        let entries = history { recent in
            recent.add("open gmail", app: "", at: now - 3000, answer: "Opened Gmail.", steps: [])
        }
        #expect(Chat.task("open maps", history: entries, now: now) == "open maps")
    }
}
