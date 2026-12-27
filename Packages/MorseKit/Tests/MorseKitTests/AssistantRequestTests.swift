import Foundation
import MorseModels
import MorseVisuals
import Testing

@testable import MorseShell

@Suite struct AssistantRequestTests {
    private let now = Date.now

    @Test func openTheRecentResult() throws {
        for source in [false, true] {
            var history = RecentDictations()
            history.add("Unrelated", app: "", at: now, answer: "secret", steps: [])
            history.add(
                "Find the brief", app: "", at: now, answer: "Found Launch Brief.pdf.", steps: ["private step"],
                requestRoute: RequestRoute(AssistantIntent.act, context: .fresh, fromChat: source))
            history.add("private dictation", app: "Notes", at: now)
            let planner = ScriptedPlanner(pieces: [])
            let request = AssistantRequest(
                "Open it", entry: source ? .shortcut : .chat, history: history.entries, planner: planner, now: now)
            #expect(request.destination == .task(.continueAction))
            let payload = AssistantRequest.task("Open it", history: history.entries, now: now)
            #expect(payload.contains("Find the brief") && payload.contains("Launch Brief.pdf"))
            #expect(!payload.contains("secret") && !payload.contains("private"))
            let expired = AssistantRequest(
                "Open it", entry: .chat, history: history.entries, planner: planner,
                now: now + Chat.followUpWindow + 1)
            guard case .ask = expired.destination else { Issue.record("Used expired result"); return }
        }
    }

    @Test func ambiguousOrMissingReferencesStayLocal() {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for answer in [
                "Found Brief.pdf and Notes.pdf.", "Two results", "Brief.pdf\nNotes.pdf", "Nothing found.",
                "Which one?", "Done", "Found Brief.pdf.",
            ] {
                var history = RecentDictations()
                history.add("Find the brief", app: "", at: now, answer: answer, steps: [])
                let choices: Chat.Choices? =
                    answer == "Found Brief.pdf."
                    ? .init(entry: history.entries[0].id, answers: ["Brief.pdf", "Notes.pdf"]) : nil
                let request = AssistantRequest(
                    "Open it", entry: entry, history: history.entries, planner: ScriptedPlanner(pieces: []),
                    choices: choices, now: now)
                guard case .ask = request.destination else { Issue.record("Guessed from \(answer)"); continue }
            }
        }
    }
}

extension AssistantRequestTests {
    @Test func drawingRevisionAndRunningTask() throws {
        let planner = ScriptedPlanner(pieces: [])
        var history = RecentDictations()
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(#"{"kind":"crank","title":"Crank","summary":"The piston slides."}"#),
            provider: planner.provider, model: planner.model)
        var conversation = VisualConversation()
        conversation.bind(visual)
        try #require(visual.commit("Teach me how an engine works", into: &history, at: now))
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            func choose(_ text: String, replying: Bool = false) -> AssistantRequest.Destination {
                AssistantRequest(
                    text, entry: entry, history: history.entries, planner: planner, conversation: conversation,
                    replying: replying, now: now
                ).destination
            }
            #expect(choose("Open it") == .openDrawing(visual.flow.revision))
            #expect(choose("Open Safari") == .task(.local))
            #expect(choose("Make the diagram bigger") == .visual(.edit))
            #expect(choose("Why does the connecting rod move like that?") == .visual(.explain))
            #expect(choose("Draw a diagram in Figma") == .classify)
            #expect(choose("Teach me how a car engine works", replying: true) == .visual(.draw))
            for correction in ["Open it", "Use the other tab instead", "Make it shorter", "Type the words draw a cat"] {
                #expect(choose(correction, replying: true) == .correction)
            }
            let search = AssistantRequest(
                "Open it", entry: entry, history: history.entries, planner: planner, conversation: conversation,
                afterFileSearch: true, now: now)
            guard case .ask = search.destination else { Issue.record("Used a drawing behind file search"); return }
        }
        let changed = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: planner.provider, model: planner.model)
        try #require(changed.commit("Draw another", into: &history, at: now))
        for text in ["Open it", "Make the diagram bigger"] {
            let stale = AssistantRequest(
                text, entry: .shortcut, history: history.entries, planner: planner, conversation: conversation, now: now
            )
            guard case .ask = stale.destination else { Issue.record("Used a different revision"); continue }
        }
    }

    @Test func replayRepositoryRequests() async throws {
        struct Example: Decodable { let request: String }
        struct Suite: Decodable {
            struct Task: Decodable { let say: String }
            let tasks: [Task]
        }
        let folder = morseRepository.appending(path: "evals")
        let decoder = JSONDecoder()
        let suite = try decoder.decode(Suite.self, from: Data(contentsOf: folder.appending(path: "do/suite.json")))
        var prompts = Set(suite.tasks.map(\.say))
        for set in ["requests", "looks", "visuals", "conversations"] {
            let data = try Data(contentsOf: folder.appending(path: "\(set)/set.json"))
            prompts.formUnion(try decoder.decode([Example].self, from: data).map(\.request))
        }
        #expect(prompts.count >= 260)
        let planner = ScriptedPlanner(pieces: [])
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: planner.provider, model: planner.model)
        var history = RecentDictations()
        var conversation = VisualConversation()
        for active in [false, true] {
            if active {
                try #require(visual.commit("Draw traffic", into: &history, at: now))
                conversation.bind(visual)
            }
            for prompt in prompts {
                func route(_ entry: IntentPrior.Entry) async -> AssistantRequest.Destination {
                    let request = AssistantRequest(
                        prompt, entry: entry, history: history.entries, planner: planner, conversation: conversation,
                        now: now)
                    return await request.resolve(
                        planner: planner, engine: AssistantIntentTests.Fake(label: "invalid"),
                        applicationExists: { _ in false })
                }
                let typed = await route(.chat)
                let spoken = await route(.shortcut)
                #expect(typed == spoken, "\(prompt), drawing \(active)")
            }
        }
        #expect(planner.asked.withLock { $0.isEmpty })
        print("Replayed \(prompts.count) requests, fresh and with a drawing, by chat and shortcut")
    }
}
