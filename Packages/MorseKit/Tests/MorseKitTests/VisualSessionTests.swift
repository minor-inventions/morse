import Foundation
import MorseShell
import MorseVisuals
import Testing

@testable import MorseChatGPT
@testable import MorseModels

@Suite @MainActor struct VisualSessionTests {
    typealias F = VisualFixture

    @Test func inlineDrawingSurvivesSendingThinkingAndSavingText() throws {
        var history = RecentDictations()
        let visual = VisualAttachment(flow: try F.decode(F.drawing), provider: "Fixture", model: "Fixture")
        #expect(visual.commit("Draw traffic", into: &history))
        func current(_ live: Chat.Live? = nil) -> Chat.Turn? {
            Chat.inlineDrawing(in: Chat.turns(history: history.entries, live: live))
        }
        let original = try #require(current())
        var live = Chat.Live(id: history.nextID, request: "Why three servers?", steps: [])
        #expect(current(live) == original)
        live.progress = .thinking
        #expect(current(live) == original)
        history.add(live.request, app: "Morse", answer: "To distribute load.", steps: [])
        #expect(current() == original)
        #expect(Chat.inlineDrawing(in: []) == nil)
        #expect(visual.commit("Another drawing", into: &history))
        #expect(current()?.id != original.id)
    }

    @Test func partQuestionsAreReadOnly() async throws {
        let planner = ScriptedPlanner(pieces: ["Gravity pulls ", "the bob back."])
        func ask(_ index: Int, _ allowed: @MainActor () -> Bool) async -> String? {
            await VisualSession.explain(
                "Why does it swing?", title: "Clock", stages: ["Dial: Time.", "Pendulum: Bob."],
                selected: index, planner: planner, allowed: allowed)
        }
        #expect(await ask(-1) { true } == nil)
        #expect(await ask(0) { false } == nil)
        #expect(planner.asked.withLock { $0.isEmpty })
        #expect(await ask(1) { true } == "Gravity pulls the bob back.")
        let turn = try #require(planner.asked.withLock { $0.first })
        #expect(turn.frame == nil && turn.corrections.isEmpty)
        #expect(turn.text.contains("Selected: Pendulum: Bob."))
        var valid = true
        let stale = await ask(0) {
            defer { valid = false }; return valid
        }
        #expect(stale == nil)
        for output in ["  ", String(repeating: "a", count: 2049)] {
            let result = await VisualSession.explain(
                "Why?", title: "Clock", stages: ["Dial: Time."],
                selected: 0, planner: ScriptedPlanner(pieces: [output]), allowed: { true })
            #expect(result == nil)
        }
    }

    @Test func diagramQuestionsKeepTheEditableDrawing() async throws {
        let planner = ScriptedPlanner(pieces: ["B receives traffic."])
        let flow = try F.decode(F.drawing)
        let visual = VisualAttachment(flow: flow, provider: planner.provider, model: planner.model)
        var history = RecentDictations()
        #expect(visual.commit("Draw a load balancer", into: &history))
        let question = "Can you talk about server B?"
        func ask(_ item: VisualAttachment, _ revision: UUID?, _ allowed: Bool) async -> String? {
            await VisualSession.explainDrawing(
                question, visual: item, revision: revision, selected: nil, planner: planner, allowed: { allowed })
        }
        let other = VisualAttachment(flow: flow, provider: planner.provider, model: "other")
        #expect(await ask(other, flow.revision, true) == nil)
        #expect(await ask(visual, nil, true) == nil)
        #expect(await ask(visual, UUID(), true) == nil)
        #expect(await ask(visual, flow.revision, false) == nil)
        #expect(planner.asked.withLock { $0.isEmpty })
        let answer = await ask(visual, flow.revision, true)
        #expect(answer == "B receives traffic.")
        let turn = try #require(planner.asked.withLock { $0.first })
        #expect(turn.frame == nil && turn.text.contains("lb → B") && turn.text.contains("Balancer"))
        let replies = [
            Chat.Turn(id: "question", request: question, steps: [], reply: answer, aboutDrawing: flow.revision)
        ]
        let turns = Chat.turns(history: history.entries, drawingReplies: replies)
        #expect(turns.count == 2 && turns.first?.visual == visual && turns.last?.reply == answer)
        let edit = await VisualSession().respond(
            "Take B offline", entry: .chat, context: VisualRoute.context(history: history.entries),
            history: history, planner: ScriptedPlanner(pieces: [F.update("offline")]), allowed: { true })
        guard case .answer(let changed) = edit else { Issue.record("Lost drawing"); return }
        #expect(changed.commit("Take B offline", into: &history))
        #expect(Chat.turns(history: history.entries, drawingReplies: replies).last?.visual == changed)
        #expect(VisualPlayback.parse("Explain it", control: nil, stages: ["B: Server"]) == nil)
    }

    @Test func exchange() async throws {
        let session = VisualSession()
        var history = RecentDictations()
        history.add("private dictation", app: "Editor")
        let file = HistoryFile(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? file.clear() }
        for (i, request) in ["Draw a load balancer", "Take B offline", "Put it back"].enumerated() {
            let response = i == 0 ? F.drawing : F.update(i == 1 ? "offline" : "normal")
            let planner = ScriptedPlanner(pieces: response.map(String.init))
            var previews = [String]()
            let result = await session.respond(
                request, entry: .chat, context: i == 0 ? .fresh : .drawing,
                history: history, planner: planner, allowed: { true }, preview: { previews.append($0) })
            guard case .answer(let visual) = result else { Issue.record("Missing flow"); return }
            #expect(previews == [visual.flow.summary])
            let turn = try #require(planner.asked.withLock { $0.first })
            #expect(turn.frame == nil && !turn.text.contains("private dictation"))
            #expect(turn.text.contains("open Safari") == (i > 0))
            #expect(visual.commit(request, into: &history))
            if i > 0 { #expect(!visual.commit(request, into: &history)) }
        }
        try file.save(history)
        let restored = file.load()
        #expect(Chat.turns(history: restored.entries).compactMap(\.visual).count == 3)
        #expect(restored.entries.compactMap { $0.visual?.flow.nodes[2].state } == [.normal, .offline, .normal])
        let bytes = try JSONEncoder().encode(restored.entries)
        let broken = String(decoding: bytes, as: UTF8.self).replacingOccurrences(
            of: "\"version\":1", with: "\"version\":2")
        let entries = try JSONDecoder().decode([RecentDictations.Entry].self, from: Data(broken.utf8))
        #expect(entries.count == 4 && entries.allSatisfy { $0.visual == nil })
        #expect(entries.first?.answer != nil)
        history.removeAssistant()
        #expect(history.entries.count == 1)
    }

    @Test func incompleteEditsStayLocal() async throws {
        let planner = ScriptedPlanner(pieces: [])
        var history = RecentDictations()
        let visual = VisualAttachment(flow: try F.decode(F.drawing), provider: planner.provider, model: planner.model)
        #expect(visual.commit("Draw servers", into: &history))
        for request in ["Rename server B in the drawing", "Move server B in the drawing."] {
            let result = await VisualSession().respond(
                request, entry: .chat, context: .drawing, history: history, planner: planner, allowed: { true })
            guard case .fallback(let detail) = result, detail.contains("?") else {
                Issue.record("Missing clarification"); return
            }
        }
        #expect(planner.asked.withLock { $0.isEmpty })
    }

    @Test func refusalAndExpiry() async throws {
        let planner = ScriptedPlanner(pieces: [])
        let session = VisualSession()
        var history = RecentDictations()
        let visual = VisualAttachment(flow: try F.decode(F.drawing), provider: planner.provider, model: planner.model)
        #expect(visual.commit("Draw servers", into: &history))
        let refused = await session.respond(
            "Draw servers", entry: .shortcut, context: .fresh, history: history, planner: planner, allowed: { false })
        guard case .fallback = refused else { Issue.record("Privacy failure"); return }
        for offset in [601.0, 0.0] {
            if offset == 0 {
                let other = VisualAttachment(flow: visual.flow, provider: "Other", model: planner.model)
                #expect(other.commit("Draw", into: &history))
            }
            let result = await session.respond(
                "Take B offline", entry: .shortcut, context: .drawing, history: history,
                planner: planner, now: Date.now.addingTimeInterval(offset), allowed: { true })
            #expect(result == .route(.clarify))
        }
        #expect(planner.asked.withLock { $0.isEmpty })
    }

    @Test func cancelled() async {
        let session = VisualSession()
        let (stream, output) = AsyncThrowingStream<String, Error>.makeStream()
        let planner = ScriptedPlanner { _ in stream }
        output.yield(F.header + "\n")
        let result = await session.respond(
            "Draw servers", entry: .chat, context: .fresh, history: .init(), planner: planner,
            allowed: { true }, preview: { _ in session.stop() })
        output.finish()
        #expect(result == .stopped)
    }

    @Test func repairMissingAmount() async {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                let complete =
                    #"{"title":"Mix","summary":"Ingredients","kind":"scale","labels":["servings","oats","milk"],"values":[2,50,120]}"#
                let missing =
                    #"{"title":"Mix","summary":"Ingredients","kind":"scale","labels":["servings","oats"],"values":[2,50]}"#
                output.yield(turn.instructions.contains("Retry:") ? complete : missing)
                output.finish()
            }
        }
        let result = await VisualSession().respond(
            "Draw a calculator for 2 servings with 50 g oats and 120 ml milk", entry: .chat, context: .fresh,
            history: .init(), planner: planner, allowed: { true })
        guard case .answer(let visual) = result else { Issue.record("No calculator"); return }
        #expect(visual.flow.scene?.scaled(6) == [150, 360])
        #expect(planner.asked.withLock { $0.count } == 2)
    }

    @Test func malformedDrawingRetriesOnce() async {
        let planner = ScriptedPlanner { turn in
            AsyncThrowingStream { output in
                output.yield(turn.instructions.contains("Retry:") ? F.drawing : "not JSON\n")
                output.finish()
            }
        }
        let result = await VisualSession().respond(
            "Draw servers", entry: .chat, context: .fresh, history: .init(), planner: planner, allowed: { true })
        guard case .answer = result else { Issue.record("Repair failed"); return }
        #expect(planner.asked.withLock { $0.count == 2 && $0.allSatisfy { $0.frame == nil } })
        let bad = ScriptedPlanner(pieces: ["invalid"])
        _ = await VisualSession().respond(
            "Draw servers", entry: .chat, context: .fresh, history: .init(), planner: bad, allowed: { true })
        #expect(bad.asked.withLock { $0.count } == 2)
    }

    @Test func noRetryAfterPrivacyChangeOrProviderFailure() async {
        let bad = ScriptedPlanner(pieces: ["invalid"])
        var checks = 0
        _ = await VisualSession().respond(
            "Draw servers", entry: .chat, context: .fresh, history: .init(), planner: bad,
            allowed: {
                checks += 1; return checks == 1
            })
        #expect(bad.asked.withLock { $0.count } == 1)
        let offline = ScriptedPlanner { _ in
            AsyncThrowingStream { $0.finish(throwing: AssistantError.offline) }
        }
        let result = await VisualSession().respond(
            "Draw servers", entry: .chat, context: .fresh, history: .init(), planner: offline, allowed: { true })
        #expect(result == .fallback(AssistantError.offline.spoken(provider: offline.provider)))
        #expect(offline.asked.withLock { $0.count } == 1)
    }

    @Test func interruptedAfterEnd() async {
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { output in
                output.yield(F.drawing + "\n")
                output.finish(throwing: URLError(.networkConnectionLost))
            }
        }
        let result = await VisualSession().respond(
            "Draw servers", entry: .chat, context: .fresh, history: .init(),
            planner: planner, allowed: { true })
        guard case .fallback(let summary) = result else { Issue.record("Committed cut-off turn"); return }
        #expect(summary.hasPrefix("I couldn’t finish"))
        #expect(summary.contains("Traffic"))
    }

    @Test func adapters() async throws {
        let drawing = String(decoding: try JSONEncoder().encode(F.drawing), as: UTF8.self)
        let fixture = try ChatGPTFixture()
        let http = ProviderTestHTTP { request in
            if request.url?.host == "auth.openai.com" { return try fixture.respond(request) }
            if request.httpMethod == "GET" { return RouterFixture.catalog(request) }
            let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
            #expect(!body.contains("image_url") && !body.contains("input_image") && !body.contains("base64"))
            let question = body.contains("Talk about server B")
            #expect(body.contains("previous drawing reply") == question)
            #expect(question ? body.contains("Balancer") : body.contains("Draw servers"))
            let encoded = question ? #""The balancer forwards traffic to B.""# : drawing
            if request.url?.host == "api.anthropic.com" {
                return (
                    200,
                    """
                    data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":\(encoded)}}
                    data: {"type":"message_stop"}
                    """
                )
            }
            if request.url?.host == "openrouter.ai" {
                return (200, "data: {\"choices\":[{\"delta\":{\"content\":\(encoded)},\"finish_reason\":\"stop\"}]}")
            }
            return (
                200,
                """
                data: {"type":"response.output_text.delta","delta":\(encoded)}
                data: {"type":"response.completed"}
                """
            )
        }
        let providers = ModelProviders(keys: ProviderTestKeys(), http: http)
        let account = try await providers.chatGPT.complete(fixture.attempt, callback: fixture.callback, returning: nil)
        let planners: [any Planner] = [
            providers.planner(chatGPT: account.id, model: "plan-model", renew: false),
            Planners.openAI(model: "gpt-6-luna", key: "fixture", http: http),
            Planners.anthropic(model: "claude-haiku-5-5", key: "fixture", http: http),
            OpenRouterPlanner(
                model: "vision", key: "fixture", http: http, catalog: OpenRouterCatalog(http: http), effort: nil),
        ]
        for planner in planners {
            let result = await VisualSession().respond(
                "Draw servers", entry: .shortcut, context: .fresh, history: .init(),
                planner: planner, allowed: { true })
            guard case .answer(let answer) = result else {
                Issue.record("Adapter failed: \(planner.provider)"); continue
            }
            #expect(answer.flow.nodes.count == 4)
            var memory = VisualConversation()
            memory.bind(answer)
            memory.record("Explain A", answer: "previous drawing reply", revision: answer.flow.revision)
            let wrapped = memory.planner(
                planner, for: answer, route: .explain, request: "Talk about server B", context: .drawing)
            let reply = await VisualSession.explainDrawing(
                "Talk about server B", visual: answer, revision: answer.flow.revision,
                selected: nil, planner: wrapped, allowed: { true })
            #expect(reply == "The balancer forwards traffic to B.")
        }
    }
    @Test func currentTaskOnly() async throws {
        let scratch = TestFolder()
        defer { _ = scratch }
        let encoded = String(decoding: try JSONEncoder().encode(F.drawing), as: UTF8.self)
        let cli = try ClaudeFixture(
            scratch,
            answer: """
                echo '{"type":"system","subtype":"init","session_id":"synthetic-session","model":"claude-test","tools":[],"mcp_servers":[],"plugins":[],"skills":[]}'
                printf '%s\\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":\(encoded)}}}'
                echo '{"type":"result","subtype":"success","is_error":false,"stop_reason":"end_turn"}'
                """)
        _ = try await cli.client.models()
        let planner = ClaudeCLIPlanner(client: cli.client, model: "claude-test")
        var history = RecentDictations()
        history.add("private past request", app: "Morse", answer: "private reply", steps: [])
        let session = VisualSession()
        let result = await session.respond(
            "Draw servers", entry: .chat, context: .fresh, history: history, planner: planner, allowed: { true })
        guard case .answer(let answer) = result else { Issue.record("No Claude Code answer"); return }
        #expect(answer.commit("Draw servers", into: &history))
        let edit = await session.respond(
            "Take B offline", entry: .chat, context: .drawing, history: history, planner: planner, allowed: { true })
        #expect(edit == .route(.clarify))
        let requests = try String(describing: cli.requests())
        #expect(!requests.contains("private past") && !requests.contains("private reply"))
    }

    @Test func historyBudget() throws {
        let large = VisualAttachment(
            flow: try F.decode(F.drawing), provider: "Test", model: String(repeating: "a", count: 31000))
        var history = RecentDictations()
        for _ in 0..<150 { #expect(large.commit("Draw", into: &history)) }
        let kept = history.entries.compactMap(\.visual)
        let bytes = try JSONEncoder().encode(large).count
        #expect(kept.count == 4194304 / bytes)
        #expect(history.entries.last?.visual == nil && history.entries.last?.answer != nil)
        let oversized = VisualAttachment(
            flow: large.flow, provider: "Test", model: String(repeating: "b", count: 32768))
        #expect(oversized.commit("Draw", into: &history))
        #expect(history.entries.first?.visual == nil)
        #expect(history.entries.compactMap(\.visual).count == kept.count)
    }
}
