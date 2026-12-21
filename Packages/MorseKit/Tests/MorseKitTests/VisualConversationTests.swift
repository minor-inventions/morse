import Foundation
import MorseModels
import MorseShell
import Testing

@MainActor @Suite struct VisualConversationTests {
    private func drawing(model: String = "scripted") throws -> VisualAttachment {
        VisualAttachment(flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Test", model: model)
    }

    @Test func benchmark() throws {
        let cases = VisualConversationBenchmark.cases
        #expect(cases.count == 50 && Set(cases.map(\.prompt)).count == 50)
        for item in cases {
            for entry in [VisualRoute.Entry.chat, .shortcut] {
                for (request, route) in item.turns {
                    let context: VisualRoute.Context = route == .draw ? .fresh : .drawing
                    #expect(VisualRoute.choose(request, context: context, entry: entry) == route, "\(request)")
                }
            }
        }
    }

    @Test func referents() {
        for request in ["That one", "And the other side?", "Why does it do that?", "Does it matter?", "Go on"] {
            #expect(VisualRoute.choose(request, context: .drawing, entry: .chat) == .explain)
            #expect(VisualRoute.choose(request, context: .fresh, entry: .chat) != .explain)
        }
        #expect(VisualRoute.choose("Move it left", context: .drawing, entry: .shortcut) == .edit)
        #expect(VisualRoute.choose("Explain it and open Mail", context: .drawing, entry: .chat) == .clarify)
    }

    @Test func threadSurvivesEdits() async throws {
        var history = RecentDictations()
        var memory = VisualConversation()
        let visual = try drawing()
        #expect(visual.commit("Draw traffic", into: &history))
        memory.bind(visual)
        memory.record("Which server?", answer: "Server B is the replica.", revision: visual.flow.revision)
        let edit = ScriptedPlanner(pieces: [VisualFixture.update("offline")])
        let request = "Take that one offline"
        let planner = memory.planner(edit, for: visual, route: .edit, request: request, context: .drawing)
        let result = await VisualSession().respond(
            request, entry: .shortcut, context: .drawing, history: history, planner: planner, allowed: { true })
        guard case .answer(let changed) = result else { Issue.record("Edit failed"); return }
        #expect(edit.asked.withLock { $0.first?.text.contains("replica") == true })
        #expect(changed.commit(request, into: &history))
        memory.bind(changed, replacing: visual.flow.revision, edit: request)
        memory.record("late", answer: "stale", revision: visual.flow.revision)
        let question = "Why does it do that?"
        let model = ScriptedPlanner(pieces: ["It is offline."])
        let follow = memory.planner(model, for: changed, route: .explain, request: question, context: .drawing)
        let reply = await VisualSession.explainDrawing(
            question, visual: changed, revision: memory.revision, selected: nil, planner: follow, allowed: { true })
        #expect(reply == "It is offline.")
        let turn = try #require(model.asked.withLock { $0.first })
        #expect(turn.text.contains("replica") && turn.text.contains(request))
        #expect(!turn.text.contains("stale") && turn.frame == nil)
        #expect(!Chat.task("Open Mail", history: history.entries).contains("replica"))
    }

    @Test func keepNamedTopicAcrossPronouns() throws {
        var memory = VisualConversation()
        let visual = try drawing()
        memory.bind(visual)
        let revision = visual.flow.revision
        memory.record("Tell me about the piston.", answer: "It attaches to a connecting rod.", revision: revision)
        for _ in 0..<4 {
            memory.record("Why is that?", answer: "The connecting rod moves.", revision: revision)
        }
        func prompt() -> String {
            let base = ScriptedPlanner(pieces: [])
            let follow = memory.planner(base, for: visual, route: .edit, request: "Highlight it", context: .drawing)
            _ = follow.plan(PlannerTurn(instructions: "", text: "Highlight it", frame: nil))
            return base.asked.withLock { $0[0].text }
        }
        #expect(prompt().contains("piston"))
        let question = "Why is that one important?"
        let base = ScriptedPlanner(pieces: [])
        let follow = memory.planner(base, for: visual, route: .explain, request: question, context: .drawing)
        _ = follow.plan(PlannerTurn(instructions: "", text: question, frame: nil))
        #expect(base.asked.withLock { $0[0].text.hasSuffix(#"Why is the part named "piston" important?"#) })
        memory.record("What about the flywheel?", answer: "It stores energy.", revision: revision)
        #expect(!prompt().contains("piston") && prompt().contains("flywheel"))
        memory.record("And the other one?", answer: "The crank.", revision: revision)
        #expect(!prompt().contains("Last subject"))
    }

    @Test func captionOnlyHighlightIsNotAnEdit() async throws {
        var history = RecentDictations()
        let visual = try drawing()
        #expect(visual.commit("Draw servers", into: &history))
        let planner = ScriptedPlanner(pieces: [VisualFixture.update("normal")])
        let result = await VisualSession().respond(
            "Highlight B", entry: .chat, context: .drawing, history: history,
            planner: planner, allowed: { true })
        guard case .fallback = result else { Issue.record("No-op accepted"); return }
        #expect(planner.asked.withLock { $0.count == 2 })
        #expect(history.entries.first?.visual == visual)
    }

    @Test func selectionAndExplicitEdits() throws {
        let flow = try VisualFixture.decode(#"{"kind":"crank","title":"Engine","summary":"Engine motion"}"#)
        let visual = VisualAttachment(flow: flow, provider: "Test", model: "scripted")
        var memory = VisualConversation()
        memory.bind(visual)
        func prompt(_ request: String, focus: Int? = nil) -> String {
            let base = ScriptedPlanner(pieces: [])
            let follow = memory.planner(
                base, for: visual, route: .edit, request: request, context: .drawing, focus: focus)
            _ = follow.plan(PlannerTurn(instructions: "", text: request, frame: nil))
            return base.asked.withLock { $0[0].text }
        }
        #expect(prompt("Highlight it", focus: 2).contains("piston slides"))
        #expect(prompt("Highlight it", focus: 99) == "Highlight it")
        memory.record("Tell me about the piston", answer: "It slides.", revision: flow.revision)
        #expect(!prompt("Highlight the rod").contains("Last subject"))
        memory.bind(visual, replacing: flow.revision, edit: "Highlight the rod in amber")
        let follow = prompt("Move it")
        #expect(follow.contains(#"Last subject named by the user (JSON data): "rod""#))
        #expect(follow.hasSuffix("Move it"))
    }

    @Test func boundaries() throws {
        let original = try drawing()
        var memory = VisualConversation()
        memory.bind(original)
        for n in 0..<7 { memory.record("q\(n)", answer: "reply-\(n)", revision: original.flow.revision) }
        #expect(memory.replies.count == 4)
        func probe(_ item: VisualAttachment, _ route: VisualRoute, _ context: VisualRoute.Context) -> String {
            let base = ScriptedPlanner(pieces: [])
            let planner = memory.planner(base, for: item, route: route, request: "it", context: context)
            _ = planner.plan(PlannerTurn(instructions: "", text: "it", frame: nil))
            return base.asked.withLock { $0.first?.text ?? "" }
        }
        let text = probe(original, .explain, .drawing)
        #expect(!text.contains("reply-2") && text.contains("reply-3") && text.contains("reply-6"))
        for route in [VisualRoute.act, .local, .guide, .clarify, .draw] {
            #expect(probe(original, route, .drawing) == "it")
        }
        #expect(probe(original, .edit, .ambiguous) == "it")
        #expect(probe(try drawing(), .edit, .drawing) == "it")
        memory.bind(original)
        #expect(probe(original, .explain, .drawing) == "it")
        memory.record("q", answer: "private", revision: original.flow.revision)
        let other = try drawing(model: "other")
        memory.bind(other, replacing: original.flow.revision)
        #expect(memory.replies.isEmpty && probe(other, .edit, .drawing) == "it")
    }
}
