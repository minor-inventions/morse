import Foundation
import MorseCore
import Testing

@testable import MorseShell

@Suite struct ChatReplyTests {
    @Test("Typing binds to the current task and editing cannot retarget a late draft")
    func draft() {
        var draft = Chat.Draft()
        let id = UUID()
        draft.edit("use", during: id)
        draft.edit("use Outlook", during: nil)
        #expect(draft.destination == .reply(id))
        draft.tooLate()
        #expect(draft.text == "use Outlook")
        #expect(draft.destination == .newRequest)
        #expect(draft.late)
        draft.edit("", during: nil)
        #expect(!draft.late)
        draft.edit("another task", during: nil)
        #expect(draft.destination == .newRequest)
    }

    @Test("Blank edits release the old task without deleting formatting", arguments: [" ", "\n", "\t", "\n    "])
    func blankDraft(blank: String) {
        let old = UUID()
        var draft = Chat.Draft()
        draft.edit("old reply", during: old)
        draft.edit(blank, during: old)
        #expect(draft.text == blank)
        let recording = draft.recording(during: nil)
        #expect(!recording.skipsCleanup)
        draft.append("New request", from: recording)
        #expect(draft.destination == .newRequest)
        #expect(draft.text == blank + "New request")

        draft.edit("", during: nil)
        draft.edit(blank, during: old)
        draft.edit(blank + "New request", during: nil)
        #expect(draft.destination == .newRequest)
        draft.tooLate()
        draft.edit(blank, during: nil)
        #expect(!draft.late)
        let next = UUID()
        draft.edit(blank + "New reply", during: next)
        #expect(draft.destination == .reply(next))
    }

    @Test("Dictation preserves typed separators and indentation", arguments: [" ", "  ", "\n", "\n    ", "\n\t"])
    func dictatedSpacing(separator: String) {
        var draft = Chat.Draft()
        draft.edit("Subject" + separator, during: nil)
        draft.append(" Next ", from: draft.recording(during: nil))
        #expect(draft.text == "Subject" + separator + "Next")
    }

    @Test("A dictated correction goes to the task that was running when the mic opened")
    func dictated() {
        var draft = Chat.Draft()
        let id = UUID()
        let first = draft.recording(during: id)
        let second = draft.recording(during: nil)
        #expect(first.skipsCleanup && !second.skipsCleanup)
        draft.append("use Outlook", from: first)
        #expect(draft.destination == .reply(id))
        draft.append("not Mail", from: second)
        #expect(draft.text == "use Outlook not Mail")
        #expect(draft.destination == .reply(id))
    }

    @Test("Typing while a late correction transcribes cannot turn it into a new request")
    func delayedRecording() {
        let id = UUID()
        var draft = Chat.Draft()
        let recording = draft.recording(during: id)
        draft.edit("Please", during: nil)
        draft.append("use Outlook", from: recording)
        #expect(draft.destination == .reply(id))
        #expect(draft.text == "Please use Outlook")
    }

    @Test("Dictating into an older draft never moves it to another run", arguments: [true, false])
    func olderDraft(late: Bool) {
        var draft = Chat.Draft()
        draft.edit("Another flight", during: late ? UUID() : nil)
        if late { draft.tooLate() }
        let next = UUID()
        let recording = draft.recording(during: next)
        #expect(recording.skipsCleanup)
        draft.append("on Friday", from: recording)
        #expect(draft.text == "Another flight on Friday")
        #expect(draft.destination == .newRequest)
        #expect(draft.late == late)
        draft.edit("", during: next)
        draft.append("use Outlook", from: draft.recording(during: next))
        #expect(draft.destination == .reply(next))
    }

    @Test("The same step can happen on both sides of a correction")
    func repeated() throws {
        var live = Chat.Live(id: 1, request: "Pick a flight", steps: ["Clicking"])
        live.correct("The other one")
        live.progress = .step("Clicking")
        live.record("Clicking", progress: live.progress)
        let turn = try #require(Chat.turns(history: [], live: live).last)
        let message = turn.message(during: .assistant(.working("Clicking")))
        #expect(turn.segments(above: message).map { Array($0.steps) } == [["Clicking"], []])
        var recent = RecentDictations()
        recent.add(live.request, app: "", answer: "Picked", steps: live.steps, corrections: live.corrections)
        let saved = try #require(Chat.turns(history: recent.entries).last)
        #expect(saved.segments(above: nil).map { Array($0.steps) } == [["Clicking"], ["Clicking"]])
    }

    @Test("A live task keeps the composer and its mic while the countdown stays in the transcript")
    func composer() {
        let session = SharedPill.Session(.confirming(.init(target: "Send", remaining: 2)))
        #expect(SharedPill.shown(dictation: .idle, session: session, chatOpen: true) == .chat(.ready))
        #expect(SharedPill.shown(dictation: .listening, session: session, chatOpen: true) == .chat(.listening))
        #expect(SharedPill.shown(dictation: .working, session: session, chatOpen: true) == .chat(.working))
        let strip = SharedPill.shown(dictation: .idle, session: session)
        #expect(strip == .assistant(.confirming(label: "Send", remaining: 2)))
        let failed = SharedPill.shown(dictation: .problem(.noSound), session: session, chatOpen: true)
        #expect(failed == .chat(.ready))
        let panel = CGRect(x: 0, y: 0, width: 520, height: 500)
        let row = CGSize(width: 300, height: 80)
        #expect(Pill.clickArea(failed, panel: panel, drawn: row) == panel)
        let live = Chat.Live(id: 1, request: "send it", steps: [])
        let turn = Chat.turns(history: [], live: live).last
        #expect(turn?.message(during: strip)?.state == .countdown(remaining: 2))
    }

    @Test("The working strip opens the composer in Background only")
    func strip() {
        let panel = CGRect(x: 0, y: 0, width: 520, height: 500)
        let size = CGSize(width: 160, height: 32)
        let working = Pill.assistant(.working("Looking"))
        #expect(Pill.clickArea(working, panel: panel, drawn: size, canReply: true)?.size == size)
        #expect(Pill.clickArea(working, panel: panel, drawn: size, canReply: false) == nil)
    }

    @Test("Corrections stay in the same conversation and history keeps full typing local")
    func transcript() throws {
        var recent = RecentDictations()
        var live = Chat.Live(id: recent.nextID, request: "Draft a note", steps: [])
        live.record("Typing…", progress: .typing("private step text"))
        live.correct("Use Outlook")
        live.record("Open Outlook", progress: nil)
        live.correct("Make it short")
        live.record("Typing…", progress: .typing("another private step"))
        let running = try #require(Chat.turns(history: [], live: live).last)
        #expect(running.corrections.map(\.text) == ["Use Outlook", "Make it short"])
        recent.add(
            live.request, app: "", answer: "Drafted", steps: live.steps, fullTyping: live.fullTyping,
            corrections: live.corrections)
        let data = try JSONEncoder().encode(recent.entries)
        let history = try JSONDecoder().decode([RecentDictations.Entry].self, from: data)
        let saved = try #require(Chat.turns(history: history).last)
        #expect(saved.id == running.id && saved.corrections == running.corrections)
        #expect(saved.fullTyping[0] == "private step text")
        let segments = saved.segments(above: nil)
        #expect(segments.map(\.request) == ["Draft a note", "Use Outlook", "Make it short"])
        #expect(segments.map { Array($0.steps) } == [["Typing…"], ["Open Outlook"], ["Typing…"]])
        #expect(saved.fullTyping[segments[2].steps.startIndex] == "another private step")
        let followUp = Chat.task("Send it", history: history)
        #expect(followUp.contains("Use Outlook") && followUp.contains("Make it short"))
        #expect(!followUp.contains("private step text"))
    }
}
