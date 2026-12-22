import Foundation
import MorseModels
import MorseVisuals
import Testing

@testable import MorseShell

@MainActor @Suite struct VisualConversationTests {
    private func drawing(model: String = "scripted") throws -> VisualAttachment {
        VisualAttachment(flow: try VisualFixture.decode(VisualFixture.drawing), provider: "Test", model: model)
    }

    @Test func benchmark() throws {
        let cases = VisualConversationBenchmark.cases
        #expect(cases.count == 100 && Set(cases.map(\.prompt)).count == 100)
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
            "Highlight the busiest server", entry: .chat, context: .drawing, history: history,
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
        memory.bind(visual, replacing: flow.revision, edit: "Highlight it in amber", selectedPart: "piston")
        #expect(prompt("What changed?").contains(#""requestedHighlight":"piston""#))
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
    @Test func groundedEditsKeepTheOriginalScene() async throws {
        let samples = [
            (#""kind":"crank""#, "piston", 2),
            (
                ##""kind":"canvas","document":{"version":1,"controls":[],"duration":3,"layers":[{"id":"moon","shape":"ellipse","points":[20,20,30,30],"colors":["#FFFFFF"],"motion":{"input":"time","dx":10,"dy":0,"degrees":0}}]}"##,
                "moon", 0
            ),
            (#""kind":"gears","values":[36,12]"#, "smaller gear", 1),
            (#""kind":"pendulum""#, "bob", 0),
            (#""kind":"solar""#, "Earth", 2),
            (#""kind":"airfoil""#, "airfoil", 0),
            (#""kind":"bars","values":[90,2,70],"labels":["A","B","C"]"#, "shortest bar", 1),
            (#""kind":"line","values":[1,3,2],"labels":["A","B","C"]"#, "last point", 2),
        ]
        for (fields, name, index) in samples {
            let flow = try VisualFixture.decode(#"{"title":"Test","summary":"Original","# + fields + "}")
            let visual = VisualAttachment(flow: flow, provider: "Test", model: "scripted")
            var history = RecentDictations()
            #expect(visual.commit("Draw", into: &history))
            var memory = VisualConversation()
            memory.bind(visual)
            memory.record("Tell me about the \(name).", answer: "A related part.", revision: flow.revision)
            let planner = ScriptedPlanner(pieces: [])
            let request = "Highlight it in amber and keep everything else."
            let result = await VisualSession().respond(
                request, entry: .chat, context: .drawing, history: history, planner: planner, conversation: memory,
                allowed: { true })
            guard case .answer(let changed) = result else { Issue.record("Missing \(name)"); continue }
            #expect(planner.asked.withLock { $0.isEmpty })
            #expect(changed.flow.revision != flow.revision)
            #expect(changed.flow.scene?.highlight == index)
            #expect(changed.flow.scene?.kind == flow.scene?.kind)
            #expect(changed.flow.scene?.values == flow.scene?.values)
            #expect(changed.flow.scene?.hasMotion == flow.scene?.hasMotion)
            #expect(changed.flow.scene?.range == flow.scene?.range)
            let saved = try JSONEncoder().encode(changed)
            #expect(try JSONDecoder().decode(VisualAttachment.self, from: saved) == changed)
            #expect(changed.commit(request, into: &history))
            #expect(!changed.commit(request, into: &history))
            #expect(flow.scene?.highlight == nil)
        }
    }

    @Test func rejectStaticReplacement() async throws {
        let flow = try VisualFixture.decode(#"{"title":"Original","summary":"Spinning","kind":"crank"}"#)
        var history = RecentDictations()
        let original = VisualAttachment(flow: flow, provider: "Test", model: "scripted")
        #expect(original.commit("Draw", into: &history))
        let planner = ScriptedPlanner(pieces: [
            ##"{"title":"Changed","summary":"Bright","kind":"art","marks":[{"shape":"oval","p":[10,10,80,80],"color":"#FFCC00"}]}"##
        ])
        let result = await VisualSession().respond(
            "Highlight the moving pin", entry: .chat, context: .drawing, history: history, planner: planner,
            allowed: { true })
        guard case .fallback = result else { Issue.record("Lost animation"); return }
        #expect(planner.asked.withLock { $0.count == 2 })
        #expect(history.entries.first?.visual == original)
    }
    @Test func groundedTargetsRespectAmbiguityAndSelection() throws {
        let flow = try VisualFixture.decode(
            #"{"title":"Test","summary":"Original","kind":"bars","labels":["A","B","C"],"values":[12,12,12]}"#)
        #expect(throws: VisualError.self) { try flow.highlighting("shortest bar") }
        #expect(try flow.highlighting("middle bar")?.scene?.highlight == 1)
        #expect(try flow.highlighting("smaller gear") == nil)
        let graph = try drawing()
        let changed = try #require(try graph.flow.highlighting("B"))
        #expect(changed.edges == graph.flow.edges)
        #expect(changed.nodes.filter { $0.state == .emphasized }.map(\.id) == ["B"])
        var memory = VisualConversation()
        memory.bind(graph)
        memory.record("Explain B", answer: "Also C", revision: graph.flow.revision)
        #expect(memory.highlightTarget("Highlight it", revision: UUID(), selectedPart: nil) == nil)
        #expect(
            memory.highlightTarget("Highlight it", revision: graph.flow.revision, selectedPart: "A") == "A")
        #expect(try graph.flow.highlighting("B in blue") == nil)
    }
    @Test func groupedObjectsAndSelection() async throws {
        let flow = try VisualFixture.decode(
            ##"""
            {"kind":"art","title":"Harbor","summary":"Two boats","control":"Move","marks":[{"shape":"rect","p":[0,0,720,360],"color":"#AABBCC"},{"shape":"rect","part":"blue boat","p":[500,90,120,90],"color":"#2244EE"},{"shape":"oval","part":"red boat","p":[40,90,120,90],"color":"#EE4422"},{"shape":"stroke","part":"Red boat","p":[100,130,100,30],"color":"#AAAAAA"},{"shape":"oval","part":"sun","p":[100,120,40,40],"dx":210,"color":"#FFDD33"}]}
            """##)
        let scene = try #require(flow.scene)
        #expect(scene.targets == ["blue boat", "red boat", "sun"])
        #expect(scene.object(at: CGPoint(x: 120, y: 140), value: 0) == 2)
        #expect(scene.object(at: CGPoint(x: 120, y: 140), value: 100) == 1)
        #expect(scene.object(at: CGPoint(x: 100, y: 50), value: 0) == 1)
        #expect(scene.object(at: CGPoint(x: 41, y: 91), value: 0) == nil)
        #expect(scene.object(at: CGPoint(x: 600, y: 130), value: 0) == 0)
        let updated = try #require(try flow.highlighting("boat on the left"))
        #expect(updated.scene?.highlight == 1 && updated.scene?.marks == scene.marks)
        #expect(try flow.highlighting("right boat")?.scene?.highlight == 0)
        #expect(try flow.highlighting("left sun") == nil)
        let planner = ScriptedPlanner(pieces: ["It is the red boat."])
        let visual = VisualAttachment(flow: flow, provider: planner.provider, model: planner.model)
        _ = await VisualSession.explainDrawing(
            "What is this?", visual: visual, revision: flow.revision, selected: 1, planner: planner, allowed: { true })
        #expect(planner.asked.withLock { $0.first?.text.contains("Selected: red boat: left") == true })
        #expect(try JSONDecoder().decode(Flow.self, from: JSONEncoder().encode(updated)) == updated)
    }

    @Test func visibleHighlightRequired() async throws {
        let flow = try VisualFixture.decode(
            ##"{"kind":"art","title":"View","summary":"Light","marks":[{"shape":"oval","part":"red light","p":[20,30,40,50],"color":"#990011"},{"shape":"rect","p":[0,0,720,360],"color":"#222222"}]}"##
        )
        #expect(flow.scene?.object(at: CGPoint(x: 40, y: 50), value: 0) == nil)
        #expect(try flow.highlighting("light")?.scene?.highlight == 0)
        var history = RecentDictations()
        let planner = ScriptedPlanner(pieces: [])
        let visual = VisualAttachment(flow: flow, provider: planner.provider, model: planner.model)
        #expect(visual.commit("Draw", into: &history))
        let session = VisualSession(inspect: { scene in scene.highlight == nil ? nil : "Hidden" })
        let result = await session.respond(
            "Highlight the light", entry: .chat, context: .drawing, history: history, planner: planner,
            allowed: { true })
        guard case .fallback = result else { Issue.record("Accepted an invisible edit"); return }
        #expect(planner.asked.withLock { $0.isEmpty })
        #expect(history.entries.first?.visual == visual)
        #expect(throws: VisualError.self) {
            try VisualFixture.decode(
                ##"{"kind":"art","title":"A","summary":"B","marks":[{"shape":"oval","part":" ","p":[10,20,40,50],"color":"#111111"}]}"##
            )
        }
    }

    @Test func spatialReferences() throws {
        for (i, item) in VisualConversationBenchmark.cases.enumerated() where (50..<60).contains(i) {
            let pair = [[12, 36], [32, 16], [18, 24], [40, 20], [16, 48]][(i - 50) / 2]
            let flow = try VisualFixture.decode(#"{"kind":"gears","title":"A","summary":"B","values":\#(pair)}"#)
            let expected = (pair[0] < pair[1]) == i.isMultiple(of: 2) ? 0 : 1
            #expect(try flow.highlighting(item.target)?.scene?.highlight == expected)
        }
        let gears = try VisualFixture.decode(#"{"kind":"gears","title":"A","summary":"B","values":[24,12]}"#)
        #expect(try gears.highlighting("smaller gear on the left") == nil)
        let chart = try VisualFixture.decode(
            #"{"kind":"bars","title":"A","summary":"B","values":[1,2,3],"labels":["A","B","C"]}"#)
        #expect(try chart.highlighting("rightmost bar")?.scene?.highlight == 2)
    }
    @Test func reversiblePartStyles() throws {
        let flow = try VisualFixture.decode(
            ##"{"kind":"art","title":"Signals","summary":"Lights","marks":[{"shape":"oval","part":"red light","p":[20,30,40,50],"color":"#990011","pulse":true},{"shape":"oval","part":"blue light","p":[400,0,60,60],"color":"#2111FF"}]}"##
        )
        let scene = try #require(flow.scene)
        var edits = VisualPartEdits()
        func command(_ text: String, selected: Int? = nil, at seconds: Double = 0) -> String? {
            edits.apply(text, scene: scene, selected: selected, seconds: seconds)
        }
        #expect(command("Make the light transparent")?.contains("Which part") == true)
        #expect(edits.styles.isEmpty)
        #expect(command("Make the light on the left transparent") != nil)
        #expect(edits.styles[0]?.opacity == 0.25 && edits.styles[1] == nil)
        #expect(command("Make it green") != nil)
        #expect(edits.styles[0]?.color == "43C875")
        #expect(command("Slow down just the red light", at: 2) != nil)
        #expect(edits.styles[0]?.time(4) == 3)
        #expect(command("Pause it", at: 4) != nil)
        #expect(edits.styles[0]?.time(6) == 3)
        #expect(command("Resume it", at: 6) != nil)
        #expect(edits.styles[0]?.time(7) == 4)
        #expect(command("Remove it", selected: 1) != nil)
        #expect(edits.styles[1]?.opacity == 0)
        #expect(command("Undo last edit") != nil)
        #expect(edits.styles[1] == nil && edits.styles[0]?.opacity == 0.25)
        #expect(command("Remove the blue light so I can see inside") != nil)
        #expect(scene.object(at: CGPoint(x: 430, y: 30), value: 0, hidden: edits.hidden) == nil)
        #expect(edits.notes(scene).contains("blue light: hidden"))
        edits.revealAll()
        #expect(scene.object(at: CGPoint(x: 430, y: 30), value: 0, hidden: edits.hidden) == 1)
        #expect(edits.styles[0]?.color == "43C875")
        #expect(command("Remove the file in Finder") == nil)
        #expect(command("Make it red and open Mail") == nil)
        #expect(command("Reset part edits") != nil)
        #expect(edits.styles.isEmpty && edits.last == nil)
    }

    @Test func linkedPartRatesAndUndo() throws {
        let flow = try VisualFixture.decode(#"{"kind":"crank","title":"Crank","summary":"Crank"}"#)
        let scene = try #require(flow.scene)
        var edits = VisualPartEdits()
        #expect(edits.apply("Make it transparent", scene: scene, selected: nil, subject: "piston", seconds: 0) != nil)
        #expect(edits.styles[2]?.opacity == 0.25)
        #expect(
            edits.apply("Slow down just the piston", scene: scene, selected: nil, seconds: 2)?.contains("linked")
                == true)
        #expect(edits.linkageTime(4) == 3)
        #expect(edits.apply("Pause the flywheel", scene: scene, selected: nil, seconds: 4) != nil)
        #expect(edits.linkageTime(9) == 3)
        #expect(edits.apply("Undo that edit", scene: scene, selected: nil, seconds: 9) != nil)
        #expect(edits.linkageTime(10) == 6)
    }
}
