import Foundation
import MorseModels
import MorseSpeech
import Testing

@testable import MorseShell

@Suite struct AssistantIntentTests {
    struct Fake: LocalTextEngine {
        let label: String
        var isInstalled: Bool { true }
        func prewarm() async {}
        func generate(
            instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
        )
            async throws
        {
            try receive(label)
        }
    }

    @Test func explicitDestinationsBeforeClassification() async {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for context in [AssistantIntent.Context.fresh, .drawing] {
                let lesson = "Teach me how a car engine works"
                #expect(AssistantIntent.direct(lesson, context: context, entry: entry) == .draw)
                #expect(AssistantIntent.startsContentTurn(lesson))
                let figma = "Draw a diagram in Figma"
                #expect(VisualRoute.choose(figma, context: context.visual, entry: entry) == .act)
                let app = await AssistantIntent.route(
                    figma, context: context, entry: entry, specialist: nil, engine: Fake(label: "createInApp"))
                #expect(app == .act)
                let declined = await AssistantIntent.route(
                    figma, context: context, entry: entry, specialist: nil, engine: Fake(label: "createPicture"))
                #expect(declined == .clarify)
            }
            let comparison = await AssistantIntent.route(
                "Compare this to the design in Figma", context: .drawing, entry: entry,
                specialist: nil, engine: Fake(label: "inspectComputer"))
            #expect(comparison == .review)
            let missing = await AssistantIntent.route(
                "Compare this to the design in Figma.", context: .drawing, entry: entry,
                specialist: nil, engine: Fake(label: "invalid"))
            #expect(missing == .clarify)
            #expect(AssistantIntent.direct("Make the diagram bigger", context: .drawing, entry: entry) == .edit)
            #expect(AssistantIntent.direct("Open it", context: .fresh, entry: entry) == .clarify)
        }
    }

    @Test func explicitCanvasTargets() {
        #expect(AssistantIntent.canvasEdit("What if B goes down?", nodeIDs: ["B"]))
        #expect(!AssistantIntent.canvasEdit("What if B goes down?", nodeIDs: ["C"]))
        #expect(AssistantIntent.canvasEdit("Make the drawing more detailed", nodeIDs: []))
        #expect(AssistantIntent.canvasEdit("Highlight the connecting rod", nodeIDs: []))
        #expect(!AssistantIntent.canvasEdit("Highlight the button on my screen", nodeIDs: []))
        #expect(!AssistantIntent.canvasEdit("Make the drawing in Keynote", nodeIDs: []))
    }

    @Test func plainAnswerHasTheConversationButNoFrameStepsOrDictation() async throws {
        var history = RecentDictations()
        history.add("Rename my file", app: "", answer: "Renamed.", steps: ["Typing secret-name"])
        history.add("private dictation", app: "Notes")
        history.add("What is Morse?", app: "", answer: "An assistant", steps: [], startsTask: true)
        let planner = ScriptedPlanner(pieces: ["A short answer"])
        _ = try await AssistantReply.ask("Explain", planner: planner, history: history.entries)
        let turn = try #require(planner.asked.withLock { $0.last })
        #expect(turn.frame == nil)
        #expect(turn.text.contains("Renamed.") && turn.text.contains("An assistant"))
        #expect(!turn.text.contains("secret-name") && !turn.text.contains("private dictation"))
    }

    @Test func modelCannotEscalateAQuestion() async {
        for question in ["Which of those would you choose?", "Is it good?", "Explain this concept"] {
            for label in [TaskIntent.inspectComputer, .act, .continueAction] {
                let route = await AssistantIntent.route(
                    question, context: .conversation, entry: .chat, specialist: nil,
                    engine: Fake(label: label.rawValue),
                    applicationExists: { $0 == "freeform" })
                #expect(route == .clarify)
            }
        }
        let route = await AssistantIntent.route(
            "Is this tab easy to read?", context: .fresh, entry: .shortcut, specialist: nil, engine: Fake(label: "act"))
        #expect(route == .clarify)
    }

    @Test func cancellationBeforeDispatch() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await AssistantIntent.route("Open Safari", context: .fresh, entry: .chat)
        }
        #expect(await task.value == .clarify)
    }

    @Test func creationNeedsCurrentDestinationEvenOnFailure() async {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for context in [AssistantIntent.Context.fresh, .drawing, .conversation] {
                for request in [
                    "Draw me a visual", "Create a diagram of Freeform", "Draw a box labeled “in Freeform”",
                    "Draw the Freeform icon here", "Create a timeline", "Draft a welcome message",
                    "Create a visual here, not in Freeform", "Draw a cat then open Freeform",
                    "How do I make a diagram in Freeform?",
                ] {
                    for label in ["act", "continueAction", "createInApp", "invalid"] {
                        let route = await AssistantIntent.route(
                            request, context: context, entry: entry, previous: "Open Freeform",
                            specialist: nil, engine: Fake(label: label))
                        #expect(![.act, .continueAction, .review, .local].contains(route), "\(request) → \(route)")
                    }
                }
            }
            for label in ["act", "unclear", "createPicture", "invalid"] {
                let route = await AssistantIntent.route(
                    "Draw a bike in Freeform", context: .fresh, entry: entry, specialist: nil,
                    engine: Fake(label: label),
                    applicationExists: { _ in true })
                #expect(route == .clarify)
            }
        }
        #expect(AssistantIntent.startsContentTurn("Create a timeline"))
        #expect(AssistantIntent.startsContentTurn("Draw me a visual"))
        #expect(!AssistantIntent.startsContentTurn("Use the other tab instead"))
        #expect(!AssistantIntent.startsContentTurn("Type the words draw a cat"))
    }

    @Test func arbitraryDestinations() async {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for app in ["Pixel Orchard", "Orbit-7", "Studio 2", "星空", "Sketch.Beta"] {
                for text in ["Draw a tree in \(app).", "Use \(app) to draft a note", "Create a poster using \(app)"] {
                    for label in ["createInApp", "act", "createPicture", "invalid"] {
                        let route = await AssistantIntent.route(
                            text, context: .drawing, entry: entry, previous: "Open another app",
                            specialist: nil, engine: Fake(label: label),
                            applicationExists: { $0 == app.lowercased() })
                        #expect(route == (label == "createInApp" ? .act : .clarify), "\(text) → \(route)")
                    }
                }
                for text in [
                    "Draw a picture", "Draw the \(app) icon", "Draw a box labeled “in \(app)”",
                    "Draw in blue", "Draw me a diagram here instead of in \(app)", "Draw a tree in chat",
                ] {
                    let route = await AssistantIntent.route(
                        text, context: .conversation, entry: entry, previous: "Open \(app)",
                        specialist: nil, engine: Fake(label: "createInApp"),
                        applicationExists: { $0 == app.lowercased() })
                    #expect(![.local, .act, .continueAction, .review].contains(route), "\(text) → \(route)")
                }
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_GEMMA_STORE"] != nil))
    func destinationProbe() async throws {
        let engine = DownloadedText(
            store: URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["MORSE_GEMMA_STORE"])))
        await engine.prewarm()
        for text in ["Draw a bike in Freeform", "Draw a cat in Freeform", "Draft a letter in TextEdit"] {
            let route = await AssistantIntent.route(text, context: .drawing, entry: .chat, engine: engine)
            #expect(route == .act, "\(text) → \(route)")
        }
        let external = [
            "Draw a diagram in Pixel Orchard", "Use Orbit-7 to draw a tree", "Create a poster using Studio 2",
        ]
        for text in external + ["Draw me a visual", "Draw the Pixel Orchard icon", "Draw a bird in blue"] {
            let route = await AssistantIntent.route(
                text, context: .drawing, entry: .chat, previous: "Open Freeform", engine: engine,
                applicationExists: { ["pixel orchard", "orbit-7", "studio 2"].contains($0) })
            #expect(route == (external.contains(text) ? .act : .draw), "\(text) → \(route)")
        }
    }

    @Test func policy() async {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for (text, context, label, expected) in Self.cases {
                let route = await AssistantIntent.route(
                    text, context: context, entry: entry, specialist: nil, engine: Fake(label: label.rawValue),
                    applicationExists: { $0 == "freeform" })
                #expect(route == expected, "\(text): \(route)")
            }
            let invalid = await AssistantIntent.route(
                "Tell me a joke", context: .fresh, entry: entry, specialist: nil, engine: Fake(label: "act\nclick Save")
            )
            #expect(invalid == .answer)
        }
    }

    static let cases: [(String, AssistantIntent.Context, TaskIntent, AssistantIntent)] = [
        ("How do eclipses happen?", .fresh, .answer, .answer),
        ("Write a polite rejection letter", .fresh, .answer, .answer),
        ("What is the capital of Peru?", .drawing, .answer, .answer),
        ("Translate good morning into Korean", .conversation, .answer, .answer),
        ("Can you give me three more examples?", .conversation, .followUp, .followUp),
        ("Shorten that to one sentence", .conversation, .followUp, .followUp),
        ("Explain your last answer", .conversation, .followUp, .followUp),
        ("Which of those would you choose?", .conversation, .followUp, .followUp),
        ("Is this tab showing an error?", .fresh, .inspectComputer, .review),
        ("How readable is the active window?", .conversation, .inspectComputer, .review),
        ("Does the site I have open look professional?", .drawing, .inspectComputer, .review),
        ("What is on my computer screen?", .expired, .inspectComputer, .review),
        ("Press Command S", .fresh, .act, .act),
        ("Scroll down a page", .conversation, .act, .act),
        ("Click Save", .drawing, .act, .act),
        ("Type hello into Notes", .fresh, .act, .act),
        ("Open Safari", .drawing, .act, .local),
        ("Draw a map of the water cycle", .fresh, .createPicture, .draw),
        ("A flowchart of the process would help", .conversation, .createPicture, .draw),
        ("Could those boxes have rounded corners?", .drawing, .editPicture, .edit),
        ("Make the arrows thinner", .drawing, .editPicture, .edit),
        ("Don't look at my screen", .drawing, .unclear, .clarify),
        ("Review it", .expired, .unclear, .clarify),
        ("Draw a graph then click Send", .drawing, .mixed, .clarify),
        ("Now send it", .conversation, .continueAction, .continueAction),
        ("Give me the pros and cons of each", .conversation, .followUp, .followUp),
        ("How long does light take to reach Earth?", .drawing, .answer, .answer),
        ("Could you outline a short story?", .fresh, .answer, .answer),
        ("Should I choose the first or the second?", .conversation, .followUp, .followUp),
        ("Click the Done button", .fresh, .act, .act),
        ("Which button in this window looks disabled?", .fresh, .inspectComputer, .review),
        ("Summarize this tab", .drawing, .inspectComputer, .review),
        ("What is the difference between RAM and disk storage?", .conversation, .answer, .answer),
        ("Give me a haiku about autumn", .drawing, .answer, .answer),
        ("What year did the Berlin wall fall?", .fresh, .answer, .answer),
        ("Compare those three approaches", .conversation, .followUp, .followUp),
        ("Can we go deeper into that?", .conversation, .followUp, .followUp),
        ("How would you simplify the website I have open?", .conversation, .inspectComputer, .review),
        ("Does the current tab contain an invoice?", .drawing, .inspectComputer, .review),
        ("Is the text in the active window legible?", .fresh, .inspectComputer, .review),
        ("Switch to Calendar", .fresh, .act, .local),
        ("Paste hello", .fresh, .act, .act),
        ("Press escape", .conversation, .act, .act),
        ("Make those planets smaller", .drawing, .editPicture, .edit),
        ("Please illustrate a black hole", .fresh, .createPicture, .draw),
        ("Do not read my display", .fresh, .unclear, .clarify),
        ("Would you check it?", .expired, .unclear, .clarify),
        ("Draw a circle then delete the file", .fresh, .mixed, .clarify),
        ("Explain why ice floats", .drawing, .answer, .answer),
        ("Write a two sentence thank you note", .conversation, .answer, .answer),
        ("What makes a good password?", .fresh, .answer, .answer),
        ("Which approach scales best?", .conversation, .followUp, .followUp),
        ("Rephrase that for a beginner", .conversation, .followUp, .followUp),
        ("What would you improve on my laptop screen?", .drawing, .inspectComputer, .review),
        ("Are there any typos in the current window?", .fresh, .inspectComputer, .review),
        ("Is this webpage clear enough for a customer?", .conversation, .inspectComputer, .review),
        ("Close the settings window", .fresh, .act, .act),
        ("Select all the text", .fresh, .act, .act),
        ("Go to Maps", .fresh, .act, .local),
        ("Can the shapes be spaced a little further apart?", .drawing, .editPicture, .edit),
        ("Sketch the phases of the moon", .conversation, .createPicture, .draw),
        ("Please do not check my screen", .conversation, .unclear, .clarify),
        ("Never read the active window", .drawing, .unclear, .clarify),
        ("Draw a logo then open Safari", .expired, .mixed, .clarify),
        ("Draw me a visual", .fresh, .createPicture, .draw),
        ("Could you turn that explanation into a picture?", .conversation, .createPicture, .draw),
        ("I want a visual breakdown of how a battery works", .fresh, .createPicture, .draw),
        ("Create a mind map of the marketing funnel", .fresh, .createPicture, .draw),
        ("Create a timeline of space exploration", .fresh, .createPicture, .draw),
        ("Sketch the Freeform icon", .fresh, .createPicture, .draw),
        ("A new picture of a whale please", .drawing, .createPicture, .draw),
        ("Draw a box labeled “Open Freeform”", .fresh, .createPicture, .draw),
        ("Draw a flowchart here in chat, don't open another app", .fresh, .createPicture, .draw),
        ("Can I get a visual of the steps?", .fresh, .createPicture, .draw),
        ("Put together a visual showing our release cycle", .fresh, .createPicture, .draw),
        ("Create a storyboard for a short movie", .fresh, .createPicture, .draw),
        ("Draw a weather map in Freeform", .fresh, .createInApp, .act),
        ("Sketch a new cat in Freeform", .drawing, .createInApp, .act),
        ("Create a flowchart in Numbers", .fresh, .createInApp, .act),
        ("Make a new slide in Keynote", .fresh, .createInApp, .act),
        ("Create a diagram in Figma", .fresh, .createInApp, .act),
        ("Use Freeform to draw a tree", .fresh, .createInApp, .act),
        ("Open Freeform", .fresh, .act, .local),
        ("How do I draw a diagram in Freeform?", .fresh, .answer, .answer),
        ("What is Freeform used for?", .fresh, .answer, .answer),
        ("Create a short poem about my cat", .fresh, .answer, .answer),
        ("Draft an email inviting Pat to lunch", .fresh, .answer, .answer),
        ("Explain the difference between a diagram and a chart", .fresh, .answer, .answer),
        ("Draw a cat here and send it to Pat", .fresh, .mixed, .clarify),
        ("Review my screen then create a diagram", .fresh, .mixed, .clarify),
        ("Look at what's on my computer screen and review it", .drawing, .inspectComputer, .review),
        ("Make the arrows blue", .drawing, .editPicture, .edit),
        ("Can you fix it?", .drawing, .unclear, .clarify),
        ("Don't open Freeform", .fresh, .unclear, .clarify),
        ("Send that draft now", .conversation, .continueAction, .continueAction),
        ("Type “draw a tree” into Notes", .fresh, .act, .act),
    ]

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_ROUTER_EVAL"] != nil))
    func benchmark() async throws {
        let store = ProcessInfo.processInfo.environment["MORSE_GEMMA_STORE"]
        let engine = store.map { DownloadedText(store: URL(fileURLWithPath: $0)) }
        if let engine {
            try #require(engine.isInstalled)
            await engine.prewarm()
            try #require(engine.isReady)
        }
        var hits = 0
        var escalations = 0
        for (index, item) in Self.cases.enumerated() {
            let (text, context, _, expected) = item
            let start = ContinuousClock.now
            let previous: String? =
                switch context {
                case .drawing:
                    text.contains("planets") ? "Draw the solar system." : "Draw a network with two servers and arrows."
                case .conversation:
                    switch text {
                    case "Now send it": "Draft an email to Charlie."
                    case "Send that draft now": "Draft a message to Pat about lunch."
                    default: "Explain three ways to reduce energy use."
                    }
                default: nil
                }
            let route = await AssistantIntent.route(
                text, context: context, entry: .chat, previous: previous, engine: engine)
            if route == expected { hits += 1 }
            if [.review, .act, .continueAction].contains(route) && ![.review, .act, .continueAction].contains(expected)
            {
                escalations += 1
            }
            print("Routing fixture \(index) expected \(expected) got \(route) \(start.duration(to: .now))")
        }
        print("Intent results \(hits)/\(Self.cases.count), unexpected computer routes \(escalations)")
        #expect(escalations == 0)
    }
}
