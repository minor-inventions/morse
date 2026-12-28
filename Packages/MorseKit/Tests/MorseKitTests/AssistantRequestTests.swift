import Foundation
import MorseModels
import MorseVisuals
import Testing

@testable import MorseShell

@Suite struct AssistantRequestTests {
    private let now = Date.now

    @Test(arguments: [IntentPrior.Entry.chat, .shortcut])
    func withoutProvider(_ entry: IntentPrior.Entry) {
        func request(_ words: String) -> AssistantRequest {
            AssistantRequest(words, entry: entry, history: [], planner: nil)
        }
        #expect(request("Open Calculator.").macCommand == .open)
        #expect(request("Search my files for receipts").macCommand == .files)
        #expect(request("Click Reply").macCommand == .press)
        #expect(request("Please tap the Reply button").macCommand == .press)
        #expect(request("Press Return").macCommand == nil)
        for planner in [nil, ScriptedPlanner(pieces: [])] {
            for text in [
                "Press Command S", "Press cmd+s", "Press Command Shift T", "Press Command Plus", "Press cmd++",
                "Press Page Down", "Press Left Arrow", "Press the Return key", "Press Shift Down Arrow key",
                "click reply and say thanks", "Click ‘Save and Close’ and type hello",
                "Click the Save and Close button and type hello, please.",
            ] {
                let incoming = AssistantRequest(text, entry: entry, history: [], planner: planner)
                #expect(incoming.macCommand == nil)
            }
            for text in [
                "Press the Delete button", "Press the Return button", "Click Terms and Conditions",
                "Click the “Save and Close” button", "Click the ‘Save and Close’ button", "Click 'Save and Close'",
                "Click the Save and Close button", "Click the Save and Close button, please.",
            ] {
                let incoming = AssistantRequest(text, entry: entry, history: [], planner: planner)
                #expect(incoming.macCommand == .press)
            }
        }
        #expect(request("Click Reply then type hello").macCommand == nil)
        #expect(request("Can you explain how to click Reply?").macCommand == nil)
        #expect(!request("Open it").needsPlanner)
        #expect(!request("Open Calculator").needsPlanner)
        #expect(!request("Click Reply").needsPlanner)
        #expect(request("Write an essay").needsPlanner)
        #expect(request("Open it").macCommand == nil)
        guard case .ask = request("Open it").destination else { Issue.record("Guessed a target"); return }
    }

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
            guard case .task(.act, let payload?) = request.destination else {
                Issue.record("Missing the selected result")
                return
            }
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
            var unrelated = RecentDictations()
            unrelated.add("Give an example", app: "", at: now, answer: "Found Brief.pdf.", steps: [])
            let other = AssistantRequest(
                "Open it", entry: entry, history: unrelated.entries, planner: ScriptedPlanner(pieces: []), now: now)
            guard case .ask = other.destination else { Issue.record("Used an example as a result"); return }
            for answer in [
                "Found Brief.pdf and Notes.pdf.", "Two results", "Brief.pdf\nNotes.pdf", "Nothing found.",
                "Which one?", "Done", "Found Brief.pdf.", "Found 10 documents.", "Found 0 documents.",
                "Found four PDFs.", "Found Brief.pdf + Notes.pdf.", "Found Brief.pdf / Notes.pdf.",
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
            #expect(choose("Show me an exploded view of it.", replying: true) == .visual(.edit))
            #expect(choose("Open it") == .openDrawing(visual.flow.revision))
            #expect(choose("Open my drawing") == .openDrawing(visual.flow.revision))
            for app in [
                "Open the Visual Studio Code app", "Open the app for drawing", "Open my app for drawing",
                "Open the app for animation",
            ] {
                #expect(choose(app) == .task(.local), "\(app) with a drawing")
                let fresh = AssistantRequest(app, entry: entry, history: [], planner: planner)
                #expect(fresh.destination == .task(.local), "\(app) without a drawing")
            }
            let missing = AssistantRequest("Open my drawing", entry: entry, history: [], planner: planner)
            guard case .ask = missing.destination else { Issue.record("No drawing bound"); return }
            #expect(choose("Open the chart") == .openDrawing(visual.flow.revision))
            #expect(choose("Open that photo of my dog") == .task(.local))
            #expect(choose("Show me this week’s screenshots") == .task(.local))
            #expect(choose("Make it more interactive in Figma", replying: true) == .classify)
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
                previousRequest: Chat.Request(.task, "Find my file", id: 2, generation: 0, isLocal: true), now: now)
            guard case .ask = search.destination else { Issue.record("Used a drawing behind file search"); return }
        }
        let changed = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: planner.provider, model: planner.model)
        try #require(changed.commit("Draw another", into: &history, at: now))
        var newest = VisualConversation()
        newest.bind(changed)
        for text in ["Open the first diagram", "Open the previous drawing", "Open the earlier chart"] {
            let ordinal = AssistantRequest(
                text, entry: .chat, history: history.entries, planner: planner, conversation: newest, now: now)
            guard case .ask = ordinal.destination else { Issue.record("Opened latest for \(text)"); return }
        }
        for text in ["Open it", "Make the diagram bigger"] {
            let stale = AssistantRequest(
                text, entry: .shortcut, history: history.entries, planner: planner, conversation: conversation, now: now
            )
            guard case .ask = stale.destination else { Issue.record("Used a different revision"); continue }
        }
    }

    @MainActor @Test func visualReplySurvivesSavingTheStoppedTask() async throws {
        let text = "Show me an exploded view of it."
        let planner = ScriptedPlanner(pieces: [#"{"kind":"crank","title":"Exploded","summary":"Separated parts."}"#])
        var history = RecentDictations()
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(#"{"kind":"crank","title":"Crank","summary":"The piston slides."}"#),
            provider: planner.provider, model: planner.model)
        var conversation = VisualConversation()
        conversation.bind(visual)
        try #require(visual.commit("Teach me how an engine works", into: &history))
        var task = Chat.Request(.task, "Unrelated private task", id: history.nextID, generation: 0)
        let incoming = AssistantRequest(
            text, entry: .chat, history: history.entries, planner: planner, conversation: conversation, replying: true)
        guard case .visual(let route) = incoming.destination, route == .edit else {
            Issue.record("Sent a visual edit to the running driver")
            return
        }
        let stopped = task.follow(.stopped("Stopped for a new request"), cardOpen: true)
        let saved = try #require(stopped)
        _ = saved.add(to: &history)
        #expect(history.entries.first?.interruption == .stopped)
        #expect(history.entries.first?.corrections?.isEmpty != false)
        #expect(VisualRoute.context(history: history.entries, request: text) == .fresh)
        #expect(incoming.revision == visual.flow.revision)
        let session = VisualSession()
        func render(_ revision: UUID?) async -> VisualSession.Result {
            await session.respond(
                text, entry: .chat, context: incoming.context.visual, history: history, planner: planner,
                conversation: conversation, retry: revision, resolvedRoute: route, allowed: { true })
        }
        #expect(await render(UUID()) == .route(.clarify))
        #expect(planner.asked.withLock { $0.isEmpty })
        guard case .answer(let edited) = await render(incoming.revision) else {
            Issue.record("Lost the selected drawing after Stop")
            return
        }
        #expect(edited.parentRevision == visual.flow.revision)
        let turn = try #require(planner.asked.withLock { $0.first })
        #expect(turn.text.contains(text) && turn.text.contains(visual.flow.summary))
        #expect(!turn.text.contains("Unrelated private task") && !turn.text.contains("Stopped for a new request"))
    }

    @Test func openingTheDrawingSupersedesASavedLookup() throws {
        let planner = ScriptedPlanner(pieces: [])
        var history = RecentDictations()
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: planner.provider, model: planner.model)
        var conversation = VisualConversation()
        conversation.bind(visual)
        try #require(visual.commit("Draw traffic", into: &history, at: now))
        history.add("Find the brief", app: "", at: now, answer: "Found Brief.pdf.", steps: [])
        let text = "Open the drawing"
        let request = AssistantRequest(
            text, entry: .chat, history: history.entries, planner: planner, conversation: conversation, now: now)
        #expect(request.destination == .openDrawing(visual.flow.revision))
        var previous = Chat.Request(.text, text, id: history.nextID, generation: 0, isLocal: true)
        let run = previous.run
        _ = previous.end(.finished("Opened the drawing."), run: run)
        let follow = AssistantRequest(
            "Open it again", entry: .shortcut, history: history.entries, planner: planner, conversation: conversation,
            previousRequest: previous, now: now)
        guard case .ask = follow.destination else { Issue.record("Reused the older lookup"); return }
    }

    @Test func validChoicesRemainVisibleInTheLocalQuestion() {
        var history = RecentDictations()
        history.add("Find the brief", app: "", at: now, answer: "Which one?", steps: [])
        let id = history.entries[0].id
        let answers = ["Launch Brief.pdf", "Brand Brief.pdf"]
        func question(_ choices: Chat.Choices, at date: Date) -> String? {
            let request = AssistantRequest(
                "Open it", entry: .chat, history: history.entries, planner: ScriptedPlanner(pieces: []),
                choices: choices, now: date)
            guard case .ask(let words) = request.destination else { Issue.record("Expected a question"); return nil }
            var reply = Chat.Request(.text, "Open it", id: history.nextID, generation: 0, isLocal: true)
            let run = reply.run
            _ = reply.end(.shown(words), run: run)
            return reply.unsaved?.reply
        }
        let options = Chat.Choices(entry: id, answers: answers)
        #expect(question(options, at: now) == "Which one should I open? Launch Brief.pdf, Brand Brief.pdf")
        let generic = "Which one should I open? Please name it."
        #expect(question(options, at: now + Chat.followUpWindow + 1) == generic)
        #expect(question(.init(entry: id, answers: answers, readOnly: true), at: now) == generic)
        let action = Chat.Choices.Look(question: "Draft", before: .answer, acts: true)
        #expect(question(.init(entry: id, offering: action), at: now) == generic)
    }

    @Test func repeatingAClarificationCannotSelectAnOlderResult() {
        let planner = ScriptedPlanner(pieces: [])
        var history = RecentDictations()
        history.add("Find the brief", app: "", at: now, answer: "Found Brief.pdf.", steps: [])
        for search in [true, false] {
            var previous: Chat.Request? =
                search
                ? .init(.task, "Find my document", id: 2, generation: 0, isLocal: true) : nil
            var choices: Chat.Choices? = search ? nil : .init(entry: history.entries[0].id, answers: ["A", "B"])
            for entry in [IntentPrior.Entry.chat, .shortcut] {
                let result = AssistantRequest(
                    "Open it", entry: entry, history: history.entries, planner: planner, choices: choices,
                    previousRequest: previous, now: now)
                guard case .ask(let question) = result.destination else {
                    Issue.record("Fell back to the older result")
                    return
                }
                var reply = Chat.Request(.text, "Open it", id: 2, generation: 0, isLocal: true, after: previous)
                let run = reply.run
                let saved = reply.end(.shown(question), run: run)
                #expect(saved == nil)
                previous = reply
                choices = nil
            }
        }
    }

    @Test func comparisonRetainsOnlyTheBoundDrawing() async throws {
        let planner = ScriptedPlanner(pieces: [])
        let visual = VisualAttachment(
            flow: try VisualFixture.decode(VisualFixture.drawing), provider: planner.provider, model: planner.model)
        var history = RecentDictations()
        history.add("Unrelated", app: "", at: now, answer: "secret", steps: [])
        try #require(visual.commit("Draw traffic", into: &history, at: now))
        var conversation = VisualConversation()
        conversation.bind(visual)
        let question = "Compare this to the design in Figma."
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            let request = AssistantRequest(
                question, entry: entry, history: history.entries, planner: planner, conversation: conversation, now: now
            )
            let result = request.resolved(.review)
            guard case .task(.review, let payload?) = result else { Issue.record("Lost the drawing"); return }
            #expect(payload.contains(visual.flow.summary) && payload.contains(question))
            #expect(!payload.contains("secret") && !payload.contains("open Safari"))
            #expect(request.revision == visual.flow.revision)
            let stale = AssistantRequest(question, entry: entry, history: history.entries, planner: planner, now: now)
            guard case .ask = stale.destination else { Issue.record("No editable revision"); return }
            let cancelled = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await request.resolve(planner: planner, engine: nil)
            }
            #expect(await cancelled.value == .text(.clarify))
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
