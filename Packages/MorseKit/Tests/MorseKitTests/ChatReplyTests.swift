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

    @Test("A dictated correction goes to the task that was running when the mic opened")
    func dictated() {
        var draft = Chat.Draft()
        let id = UUID()
        draft.append("use Outlook", from: .reply(id))
        #expect(draft.destination == .reply(id))
        draft.append("not Mail", from: .newRequest)
        #expect(draft.text == "use Outlook not Mail")
        #expect(draft.destination == .reply(id))
    }

    @Test("Typing while a late correction transcribes cannot turn it into a new request")
    func delayedRecording() {
        let id = UUID()
        var draft = Chat.Draft()
        draft.edit("Please", during: nil)
        draft.append("use Outlook", from: .reply(id))
        #expect(draft.destination == .reply(id))
        #expect(draft.text == "Please use Outlook")
    }

    @Test("A live task keeps the composer and its mic while the countdown stays in the transcript")
    func composer() {
        let session = SharedPill.Session(.confirming(.init(target: "Send", remaining: 2)))
        #expect(SharedPill.shown(dictation: .idle, session: session, chatOpen: true) == .chat(.ready))
        #expect(SharedPill.shown(dictation: .listening, session: session, chatOpen: true) == .chat(.listening))
        #expect(SharedPill.shown(dictation: .working, session: session, chatOpen: true) == .chat(.working))
        let strip = SharedPill.shown(dictation: .idle, session: session)
        #expect(strip == .assistant(.confirming(target: "Send", remaining: 2)))
        let failed = SharedPill.shown(dictation: .problem(.noSound), session: session, chatOpen: true)
        #expect(failed == .chat(.ready))
        let panel = CGRect(x: 0, y: 0, width: 520, height: 500)
        let row = CGSize(width: 300, height: 80)
        #expect(Pill.clickArea(failed, panel: panel, drawn: row) == panel)
        let live = Chat.Live(id: 1, request: "send it", steps: [])
        let turn = Chat.turns(history: [], live: live).last
        #expect(turn?.message(during: strip)?.state == .countdown)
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
