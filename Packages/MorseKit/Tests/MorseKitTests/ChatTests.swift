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

    @Test("Thinking and waiting preserve completed steps and yield to a countdown")
    func responseProgress() throws {
        var live = Chat.Live(id: 1, request: "send", steps: ["Opened Mail"], progress: .thinking)
        let pill = Pill.assistant(.working("Opened Mail"))
        let initial = try #require(Chat.turns(history: [], live: live).last)
        #expect(initial.message(during: pill)?.state == .thinking)
        live.progress = .waiting
        let turn = try #require(Chat.turns(history: [], live: live).last)
        let message = try #require(turn.message(during: pill))
        #expect(message.state == .waiting)
        #expect(message.inProgress)
        #expect(turn.chips(above: message) == ["Opened Mail"])
        let confirm = Pill.assistant(.confirming(label: "Send", remaining: 2))
        #expect(turn.message(during: confirm)?.state == .countdown(remaining: 2))
    }

    @Test("Only pending choices ask for attention and each correction keeps its own countdown targets")
    func activityStatus() {
        let turn = Chat.Turn(
            id: "1", request: "Send", steps: ["Going ahead: Send", "Going ahead: Archive", "Going ahead: Move"],
            reply: "Which folder?", choices: ["A", "B"], corrections: [.init("File it", afterSteps: 1)])
        #expect(turn.status(during: nil) == .waiting)
        #expect(turn.status(during: .assistant(.ended(.stopped, "Cancelled"))) == .stopped)
        #expect(turn.status(during: .assistant(.ended(.failed, "Offline"))) == .failed)
        #expect(turn.segments(above: nil).map(\.countdownLabels) == [["Send"], ["Archive", "Move"]])
    }

    @Test("Self-contained requests show candidate names without making them commands or saving them")
    func readOnlyChoices() throws {
        for answers in [["Preview", "TablePlus"], ["Priya A", "Priya B"]] {
            let entries = history { $0.add("Choose one", app: "", at: now, answer: "Which one?", steps: []) }
            let id = try #require(entries.first?.id)
            let offered = Chat.Choices(entry: id, answers: answers, readOnly: true)
            let turn = try #require(Chat.turns(history: entries, choices: offered, now: now).last)
            #expect(turn.reply == (["Which one?"] + answers).joined(separator: "\n"))
            #expect(turn.choices.isEmpty)
            #expect(offered.buttons.isEmpty)
            #expect(Chat.turns(history: entries, now: now).last?.reply == "Which one?")
            #expect(!Chat.task("Next", history: entries, now: now).contains(answers[0]))
            let ordinary = Chat.Choices(entry: id, answers: answers)
            #expect(Chat.turns(history: entries, choices: ordinary, now: now).last?.choices == answers)
        }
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
        let segment = turns[1].segments(above: nil)[0]
        #expect(segment.riskyIndices.map { segment.steps[$0] } == ["Going ahead: Send"])
        #expect(Chat.folded(turns[1].steps.count) == "3 steps")
        #expect(Chat.folded(1) == "1 step")
    }

    @Test("The request under way comes last, its steps as they happen, with no reply yet")
    func live() {
        let entries = history { recent in
            recent.add("open gmail", app: "", at: now - 60, answer: "Opened Gmail.", steps: [])
        }
        let turns = Chat.turns(
            history: entries, live: Chat.Live(id: 2, request: "find Priya's email", steps: ["Clicking"]), now: now,
            calendar: calendar)
        #expect(turns.map(\.request) == ["open gmail", "find Priya's email"])
        #expect(turns.last?.live == true && turns.last?.reply == nil && turns.last?.steps == ["Clicking"])
        #expect(turns.last?.day == nil)
    }

    @Test("The live request keeps its identity as the reply arrives, even after clearing the chat")
    func finishInPlace() {
        var recent = RecentDictations()
        recent.add("previous", app: "", at: now - 60, answer: "Done", steps: [])
        recent.removeAssistant()
        let live = Chat.Live(id: recent.nextID, request: "send it", steps: ["Clicking"])
        let running = Chat.turns(history: recent.entries, live: live, now: now)
        recent.add("send it", app: "", at: now, answer: "Sent.", steps: ["Clicking"])
        let done = Chat.turns(history: recent.entries, now: now)
        #expect(running.map(\.id) == done.map(\.id))
        #expect(done.map(\.reply) == ["Sent."])
    }

    @Test("Clearing all history mid-run keeps the live request's ID for the answer")
    func clearDuringRun() {
        var recent = RecentDictations()
        recent.add("previous", app: "Notes")
        let liveID = recent.nextID
        recent.removeAll()
        #expect(recent.entries.isEmpty)
        recent.add("send", app: "", answer: "Sent.", steps: [])
        #expect(recent.entries.first?.id == liveID)
    }

    @Test("The last row follows the step, speech, Esc and countdown, then keeps the full reply")
    func message() throws {
        let live = Chat.Live(id: 1, request: "send", steps: ["Clicking"])
        let turn = try #require(Chat.turns(history: [], live: live).last)
        let step = turn.message(during: .assistant(.working("Clicking")))
        #expect(step?.text == "Clicking")
        #expect(turn.chips(above: step).isEmpty)
        let said = Pill.assistant(.saying(step: "Clicking", words: "Ready"))
        var speaking = live
        speaking.progress = .caption("Ready")
        let caption = try #require(Chat.turns(history: [], live: speaking).last)
        #expect(caption.message(during: said)?.text == "Ready")
        #expect(caption.chips(above: caption.message(during: said)) == ["Clicking"])
        #expect(turn.message(during: .assistant(.working("Esc again to stop")))?.text == "Esc again to stop")
        let countdown = Pill.assistant(.confirming(label: "Send in Gmail", remaining: 2))
        #expect(turn.message(during: countdown)?.state == .countdown(remaining: 2))
        #expect(turn.message(during: countdown)?.text == "Send in Gmail")
        let entries = history { $0.add("send", app: "", at: now, answer: "The full reason.", steps: []) }
        let saved = try #require(Chat.turns(history: entries).last)
        let failure = saved.message(during: .assistant(.ended(.failed, "Short reason")))
        #expect(failure?.text == "The full reason.")
        #expect(failure?.state == .ended)
        #expect(saved.message(during: nil)?.state == .saved)
    }

    @Test("A new typing step replaces the earlier caption, with the short preview only in the chips")
    func typingAfterSpeech() throws {
        let full = "Typing “Please let me know what works for you tomorrow”"
        let preview = "Typing “Please let me know what works f…”"
        var live = Chat.Live(id: 1, request: "reply", steps: ["Clicking"], progress: .typing(full))
        live.record(preview, progress: live.progress)
        let pill = Pill.assistant(.saying(step: preview, words: "Writing a reply"))
        let typing = try #require(Chat.turns(history: [], live: live).last)
        let message = typing.message(during: pill)
        #expect(message?.text == full)
        #expect(message?.typingIndex == 1)
        #expect(message?.state == .working)
        #expect(typing.chips(above: message) == ["Clicking"])
        live.progress = .caption("Ready")
        let spoken = try #require(Chat.turns(history: [], live: live).last)
        let next = spoken.message(during: .assistant(.saying(step: preview, words: "Ready")))
        #expect(next?.text == "Ready")
        #expect(next?.state == .saying)
        #expect(spoken.message(during: .assistant(.working(preview))) == next)
        #expect(spoken.message(during: .assistant(.saying(step: preview, words: "   "))) == next)
        #expect(spoken.chips(above: next) == ["Clicking", preview])
    }

    @Test("An empty completion still leaves a reply to click", arguments: ["", "   "])
    func emptySummary(summary: String) throws {
        let entries = history { $0.add("send", app: "", at: now, answer: summary, steps: []) }
        let turn = try #require(Chat.turns(history: entries, now: now).last)
        let message = turn.message(during: .assistant(.ended(.done, summary)))
        #expect(message?.text == "Done")
        #expect(message?.state == .ended)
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

    @Test("A task a text reply chose keeps the conversation that reply saw")
    func fromReply() {
        let entries = history { recent in
            recent.add("open gmail", app: "", at: now - 14 * 3600, answer: "Opened Gmail.", steps: [])
            recent.add("what's Priya's number", app: "", at: now - 4000, answer: "555 0100", steps: [])
            recent.add("is it raining", app: "", at: now - 3000, answer: "No.", steps: [], startsTask: true)
        }
        let task = Chat.task("text her that", history: entries, fromReply: true, now: now)
        #expect(task.contains("555 0100") && !task.contains("gmail"))
        #expect(Chat.goesOn(entries, now: now) && !Chat.goesOn(entries, now: now + 13 * 3600))
    }
}
