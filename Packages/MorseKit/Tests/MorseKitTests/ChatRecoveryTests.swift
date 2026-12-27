import Foundation
import MorseDo
import MorseShell
import Testing

@testable import MorseContext

struct ChatRecoveryTests {
    @Test func sentMailboxSelection() {
        #expect(MailSent.preferred(["Inbox", "Sent"]) == 1)
        #expect(MailSent.preferred(["All Inboxes", "Sent", "All Sent"]) == 2)
        #expect(MailSent.preferred(["Inbox", "Sent", "Sent"]) == nil)
        #expect(MailSent.preferred(["Sent"]) == nil)
        #expect(MailSent.preferred(["Inbox", "Sent yesterday"]) == nil)
    }

    @MainActor @Test func editStaysOnTheSameDrawing() async throws {
        let planner = ScriptedPlanner(pieces: VisualFixture.update("offline").map(String.init))
        let flow = try VisualFixture.decode(VisualFixture.drawing)
        var history = RecentDictations()
        let visual = VisualAttachment(flow: flow, provider: planner.provider, model: planner.model)
        #expect(visual.commit("Draw servers", into: &history))
        let session = VisualSession()
        func retry(_ id: UUID) async -> VisualSession.Result {
            await session.respond(
                "Open Mail", entry: .chat, context: .drawing,
                history: history, planner: planner, retry: id, resolvedRoute: .act, allowed: { true })
        }
        guard case .route(.clarify) = await retry(UUID()) else { Issue.record("Accepted stale edit"); return }
        #expect(planner.asked.withLock { $0.isEmpty })
        guard case .answer(let next) = await retry(flow.revision) else { Issue.record("Lost drawing"); return }
        #expect(history.entries.first?.visual == visual)
        #expect(next.commit("Open Mail", into: &history))
        #expect(!next.commit("Open Mail", into: &history))
    }

    @Test("Only an attempted Mail send offers Check Sent")
    func onlyExplicitMailSend() {
        for app in ["Mail", "Messages", ""] {
            var request = Chat.Request(.task, "Reply", id: 1, generation: 1)
            if app.isEmpty {
                request.step(StepWords.goingAhead("Send"), progress: nil)
            } else {
                request.attemptedSend(in: app)
            }
            let saved = request.follow(.failed("Failed"), detail: nil, cardOpen: true)
            #expect((saved?.recovery == .sent) == (app == "Mail"))
        }
    }

    @Test func preserveDraftAndBinding() throws {
        var draft = Chat.Draft()
        draft.edit("  My unsent draft", during: UUID())
        draft.tooLate()
        let recovery = Chat.Recovery(entry: 1, generation: 2, kind: .edit(UUID(), "Trace the pin"))
        let original = draft
        let edit = try #require(Chat.RevisionDraft(recovery, editor: &draft))
        #expect(draft.text == "Trace the pin")
        draft.edit("Add labels", during: nil)
        #expect(edit.saved == original)
        #expect(edit.recovery == recovery)
    }

    @Test func continuationIsOnlyText() async throws {
        var history = RecentDictations()
        history.add("Explain lift", app: "", answer: "Wings", steps: [], interruption: .stopped)
        let entry = try #require(history.entries.first)
        let recovery = Chat.Recovery(entry: entry.id, generation: 1, kind: .reply)
        let planner = ScriptedPlanner(pieces: ["press #3", "\n", "done"])
        #expect(!recovery.matches(entry, generation: 2))
        #expect(!recovery.matches(entry, generation: 1, now: entry.date.addingTimeInterval(610)))
        let tail = await recovery.continuation(entry, generation: 1, planner: planner)
        #expect(tail == "press #3\ndone")
        #expect(planner.asked.withLock { $0.count == 1 && $0.first?.frame == nil })
        let text = try #require(tail)
        let accepted = history.completeReply(entry, tail: text)
        #expect(accepted)
        #expect(history.entries.first?.answer == "Wings\n\npress #3\ndone")
        #expect(history.entries.first?.interruption == nil)
        let duplicate = history.completeReply(entry, tail: "duplicate")
        #expect(!duplicate)
    }

    @Test func neverResumeActions() async throws {
        var history = RecentDictations()
        history.add("Send", app: "", answer: "Stopped", steps: ["Clicking"], interruption: .stopped)
        let entry = try #require(history.entries.first)
        let recovery = Chat.Recovery(entry: entry.id, generation: 1, kind: .reply)
        let planner = ScriptedPlanner(pieces: ["send"])
        let result = await recovery.continuation(entry, generation: 1, planner: planner)
        #expect(result == nil)
        #expect(planner.asked.withLock { $0.isEmpty })
        let late = history.completeReply(entry, tail: "late")
        #expect(!late)
    }

    @Test func anEditOfAnOldDrawingCanStillBeRetried() throws {
        let now = Date.now
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Test", model: "scripted")
        var recent = RecentDictations()
        #expect(visual.commit("Draw a load balancer", into: &recent, at: now - 3600))
        let entry = try #require(recent.entries.first)
        let recovery = Chat.Recovery(
            entry: entry.id, generation: 1, kind: .edit(visual.flow.revision, "Make the diagram simpler"), failed: now)
        #expect(recovery.matches(entry, generation: 1, now: now + 60))
        #expect(!recovery.matches(entry, generation: 1, now: now + 601))
        #expect(!recovery.matches(entry, generation: 2, now: now))
    }
}
