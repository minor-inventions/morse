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

    @Test("The chat shows each exchange as a turn, oldest first, labelled where the day changes, never a dictation")
    func turns() {
        let entries = history { recent in
            recent.add(
                "What's on my calendar tomorrow?", app: "Calendar", at: now - 86_400, answer: "Two meetings.",
                steps: ["Opening Calendar"])
            recent.add("hello there", app: "Notes", at: now - 600)
            recent.add(
                "Reply to Priya and say Wednesday works", app: "Chrome", at: now - 60, answer: "Sent.",
                steps: ["Opening mail.google.com", "Typing “Wednesday works”", "Going ahead: Send"])
        }
        let turns = Chat.turns(history: entries, now: now, calendar: calendar)
        #expect(turns.map(\.request) == ["What's on my calendar tomorrow?", "Reply to Priya and say Wednesday works"])
        #expect(turns.map(\.day) == ["Yesterday", "Today"])
        #expect(turns.map(\.reply) == ["Two meetings.", "Sent."])
        #expect(turns.allSatisfy { !$0.live })
        // A finished run's steps fold, but the one a countdown let through stays in sight.
        #expect(turns[1].risky == ["Going ahead: Send"])
        #expect(Chat.folded(turns[1].steps.count) == "3 steps")
        #expect(Chat.folded(1) == "1 step")
    }

    @Test("The request under way comes last, its steps as they happen, with no reply yet")
    func live() {
        let entries = history { recent in
            recent.add("open gmail", app: "", at: now - 60, answer: "Opened Gmail.", steps: [])
        }
        let turns = Chat.turns(
            history: entries, live: Chat.Live(request: "find Priya's email", steps: ["Clicking"]), now: now,
            calendar: calendar)
        #expect(turns.map(\.request) == ["open gmail", "find Priya's email"])
        #expect(turns.last?.live == true && turns.last?.reply == nil && turns.last?.steps == ["Clicking"])
        #expect(turns.last?.day == nil)
    }

    @Test("An empty history is an empty chat; only the newest exchanges show, with room")
    func limits() {
        #expect(Chat.turns(history: [], now: now).isEmpty)
        let many = history { recent in
            for minute in 0..<30 {
                recent.add("r\(minute)", app: "", at: now - Double(1800 - minute * 60), answer: "ok", steps: [])
            }
        }
        let turns = Chat.turns(history: many, now: now, calendar: calendar)
        #expect(turns.count == Chat.shown)
        #expect(turns.last?.request == "r29")
        #expect(turns.compactMap(\.day) == ["Today"])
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
        #expect(Chat.turns(history: recent.entries, now: now).isEmpty)
    }

    @Test("A request long after the last one goes alone")
    func fresh() {
        let entries = history { recent in
            recent.add("open gmail", app: "", at: now - 3000, answer: "Opened Gmail.", steps: [])
        }
        #expect(Chat.task("open maps", history: entries, now: now) == "open maps")
    }
}
