import Foundation
import MorseModels
import MorseVisuals
import Testing

@testable import MorseShell

@Suite struct ChatThreadTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func drawing(provider: String = "Test") throws -> VisualAttachment {
        VisualAttachment(flow: try VisualFixture.decode(VisualFixture.drawing), provider: provider, model: "scripted")
    }

    private func say(_ recent: inout RecentDictations, _ text: String, _ answer: String, minutesAgo: Double) {
        recent.add(text, app: "", at: now - minutesAgo * 60, answer: answer, steps: [], startsTask: true)
    }

    @Test func aDrawingIsPartOfTheConversation() throws {
        var recent = RecentDictations()
        #expect(try drawing().commit("Draw a load balancer", into: &recent, at: now - 1800))
        say(&recent, "What's a good name for a cat?", "Miso.", minutesAgo: 20)
        let text = Chat.conversation("What was B?", history: recent.entries, provider: "Test", now: now)
        #expect(text.contains("Draw a load balancer") && text.contains("Miso."))
        #expect(text.contains("lb → B") && text.contains("Balancer"))
        #expect(text.hasSuffix("Now the user asks: What was B?"))
        // Another provider never made it, so it gets the caption that chat already shares, not the drawing.
        let other = Chat.conversation("What was B?", history: recent.entries, provider: "Other", now: now)
        #expect(!other.contains("lb → B") && !other.contains("the drawing “") && other.contains("Draw a load balancer"))
    }

    @Test func aConversationSurvivesLunchButNotTheNight() {
        var recent = RecentDictations()
        say(&recent, "Yesterday's question", "Old.", minutesAgo: 60 * 30)
        say(&recent, "Plan a trip to Lisbon", "Three days is enough.", minutesAgo: 180)
        recent.add("private dictation", app: "Notes", at: now - 60)
        let text = Chat.conversation("Make it four", history: recent.entries, provider: "Test", now: now)
        #expect(text.contains("Lisbon") && !text.contains("Yesterday") && !text.contains("private dictation"))
        // Control of the Mac keeps its own short memory.
        #expect(Chat.task("Make it four", history: recent.entries, now: now) == "Make it four")
        #expect(Chat.conversation("Hi", history: [], provider: "Test", now: now) == "Hi")
    }

    @Test func longConversationsShrinkFromTheOldEnd() {
        var recent = RecentDictations()
        for n in 0..<30 {
            say(
                &recent, "question \(n)", "start\(n) " + String(repeating: "x", count: 6000) + " end\(n)",
                minutesAgo: Double(60 - n))
        }
        let text = Chat.conversation("Next", history: recent.entries, provider: "Test", now: now)
        #expect(text.count <= Chat.threadLimit + 200)
        #expect(text.contains("question 29") && text.contains("question 24") && !text.contains("question 3\n"))
        #expect(text.contains("start29") && !text.contains("end20"))
    }

    @Test func everyTextAnswerGetsTheConversation() async throws {
        var recent = RecentDictations()
        #expect(try drawing().commit("Draw a load balancer", into: &recent))
        let planner = ScriptedPlanner(pieces: ["B is a server."])
        let reply = try await AssistantReply.ask("What does B do?", planner: planner, history: recent.entries)
        #expect(reply == .text("B is a server."))
        let turn = try #require(planner.asked.withLock { $0.last })
        #expect(turn.text.contains("lb → B") && turn.frame == nil)
    }

    @Test func questionsAboutADrawingStayInHistoryAndKeepItCurrent() throws {
        var recent = RecentDictations()
        let visual = try drawing()
        #expect(visual.commit("Draw a load balancer", into: &recent, at: now - 1200))
        for n in 0..<8 {
            recent.add(
                "q\(n)", app: "Morse", at: now - Double(800 - n * 100), answer: "a\(n)", steps: [], aboutDrawing: true)
        }
        // The last question was moments ago, so the drawing is still what "it" means.
        #expect(VisualRoute.context(history: recent.entries, now: now) == .drawing)
        #expect(AssistantIntent.Context(history: recent.entries, now: now) == .drawing)
        #expect(Chat.drawing(in: recent.entries, now: now)?.visual == visual)
        let turns = Chat.turns(history: recent.entries, now: now)
        #expect(turns.count == Chat.shown && turns.first?.visual == visual && turns.last?.reply == "a7")
        // Never handed to the part that operates the Mac.
        #expect(!Chat.task("Open Mail", history: recent.entries, now: now).contains("a7"))
        let saved = try JSONEncoder().encode(recent.entries)
        #expect(try JSONDecoder().decode([RecentDictations.Entry].self, from: saved) == recent.entries)
        let changed = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Test", model: "scripted",
            parent: visual.flow.revision)
        #expect(changed.commit("Take B offline", into: &recent, at: now))
        #expect(changed.ancestors(in: recent.entries) == [visual])
    }

    @Test func namingTheDrawingBringsItBack() throws {
        var recent = RecentDictations()
        #expect(try drawing().commit("Draw a load balancer", into: &recent, at: now - 3600))
        say(&recent, "What's a good name for a cat?", "Miso.", minutesAgo: 1)
        func context(_ request: String) -> VisualRoute.Context {
            VisualRoute.context(history: recent.entries, request: request, now: now)
        }
        for request in ["Go back to the diagram", "Make the drawing blue", "Explain the diagram you drew"] {
            #expect(context(request) == .drawing)
            #expect(AssistantIntent.Context(history: recent.entries, request: request, now: now) == .drawing)
        }
        for request in [
            "Make it shorter", "Move the window left", "What does the chart in my spreadsheet say?",
            "Draw a diagram of a queue", "Is the diagram on my screen readable?",
        ] {
            #expect(context(request) == .fresh)
        }
        #expect(VisualRoute.context(history: [], request: "Explain the diagram", now: now) == .fresh)
    }

    @Test func questionsAreAnsweredInsteadOfAskedBack() {
        #expect(!AssistantIntent.clarify.asksFirst("Why is that one bigger?", context: .drawing))
        #expect(!AssistantIntent.clarify.asksFirst("What was the point of it?", context: .expired))
        for request in ["Go back to the diagram. Which one was down?", "Add up all four"] {
            #expect(!AssistantIntent.clarify.asksFirst(request, context: .drawing))
        }
        for request in ["Move it", "Can you fix it?", "Add another one"] {
            #expect(AssistantIntent.clarify.asksFirst(request, context: .expired))
        }
        #expect(
            AssistantIntent.resolve(.followUp, text: "Say that again", context: .expired, prior: .clarify) == .followUp)
    }

    @Test func followUpsToAnIllustratedAnswerMeanItsWords() throws {
        var recent = RecentDictations()
        say(&recent, "How would three servers share traffic?", "Evenly, 300 each.", minutesAgo: 1)
        let answer = try #require(recent.entries.first)
        let visual = try drawing()
        let added = recent.illustrate(answer, with: visual, now: now)
        #expect(added)
        let entry = try #require(recent.entries.first)
        #expect(entry.isIllustrated && entry.answer == "Evenly, 300 each." && entry.visual == visual)
        // "Make it shorter" is about the answer. Naming the drawing still edits it.
        #expect(VisualRoute.context(history: recent.entries, request: "Make it shorter", now: now) == .fresh)
        #expect(VisualRoute.context(history: recent.entries, request: "Make the diagram simpler", now: now) == .drawing)
        #expect(Chat.conversation("Why?", history: recent.entries, provider: "Test", now: now).contains("lb → B"))
        // A drawing the user asked for still owns "it".
        var asked = RecentDictations()
        #expect(visual.commit("Draw a load balancer", into: &asked, at: now))
        #expect(asked.entries.first?.isIllustrated == false)
        #expect(VisualRoute.context(history: asked.entries, request: "Make it shorter", now: now) == .drawing)
    }

    @Test func aLateDrawingNeverLandsOnAnotherAnswer() throws {
        var recent = RecentDictations()
        say(&recent, "How does it work?", "Like this.", minutesAgo: 2)
        let answer = try #require(recent.entries.first)
        say(&recent, "And what's for lunch?", "Soup.", minutesAgo: 1)
        let late = recent.illustrate(answer, with: try drawing(), now: now)
        #expect(!late)
        #expect(recent.entries.allSatisfy { $0.visual == nil })
        recent.removeAssistant()
        let cleared = recent.illustrate(answer, with: try drawing(), now: now)
        #expect(!cleared)
    }

    @MainActor @Test func theDrawingIsMadeFromTheAnswerAndFailsQuietly() async throws {
        var recent = RecentDictations()
        recent.add("How would three servers share traffic?", app: "", answer: "Evenly, 300 each.", steps: [])
        let good = ScriptedPlanner(pieces: [VisualFixture.drawing])
        let visual = await Chat.illustration(
            "Flow diagram: balancer to A, B and C", history: recent, planner: good, visuals: VisualSession(),
            allowed: { true })
        #expect(visual != nil)
        let sent = try #require(good.asked.withLock { $0.last?.text })
        #expect(sent.contains("Evenly, 300 each.") && sent.hasSuffix("Flow diagram: balancer to A, B and C"))
        let bad = await Chat.illustration(
            "Flow diagram", history: recent, planner: ScriptedPlanner(pieces: ["Sorry"]), visuals: VisualSession(),
            allowed: { true })
        #expect(bad == nil)
        let blocked = await Chat.illustration(
            "Flow diagram", history: recent, planner: good, visuals: VisualSession(), allowed: { false })
        #expect(blocked == nil)
    }

    @Test func editingAnIllustrationKeepsTheAnswerItIllustrated() throws {
        var recent = RecentDictations()
        say(&recent, "How would three servers share traffic?", "Evenly, 300 each.", minutesAgo: 3)
        let visual = try drawing()
        let added = recent.illustrate(try #require(recent.entries.first), with: visual, now: now)
        #expect(added)
        let edit = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Test", model: "scripted",
            parent: visual.flow.revision)
        #expect(edit.commit("Make the diagram simpler", into: &recent, at: now))
        let turns = Chat.turns(history: recent.entries, now: now)
        #expect(turns.map(\.reply) == ["Evenly, 300 each.", edit.flow.summary])
        #expect(turns[0].visual == nil && turns[1].visual == edit)
        #expect(turns[1].previousVisuals == [visual])
    }
}
