import Foundation
import MorseSpeech
import Testing

@testable import MorseShell

@Suite struct IntentClassifierTests {
    @Test func bundledModel() async throws {
        let model = IntentClassifier.shared
        let question = try #require(try await model.predict("What is the capital of Peru?", context: .drawing))
        #expect(question.intent == .answer)
        #expect(await model.tokens(String(repeating: "word ", count: 60), context: .fresh) == nil)
        #expect(await model.tokens("画一棵树", context: .fresh) == nil)
    }

    @Test func spokenRequestsKeepTheirBoundaries() async {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for prefix in ["Okay, ", "Hey Morse, ", "Um, could you "] {
                for (words, label, expected) in [
                    ("select this paragraph", "act", AssistantIntent.act),
                    ("draw a moon", "act", .draw),
                    ("draw a moon in Studio X", "createInApp", .act),
                    ("don't open Studio X", "act", .clarify),
                    ("review this tab", "act", .review),
                    ("draw a cat then send it", "act", .clarify),
                ] {
                    let route = await AssistantIntent.route(
                        prefix + words, context: .fresh, entry: entry, specialist: nil,
                        engine: AssistantIntentTests.Fake(label: label), applicationExists: { $0 == "studio x" })
                    #expect(route == expected, "\(prefix)\(words) → \(route)")
                }
            }
        }
    }

    @Test func capabilityChecks() async {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for (text, context, label, expected) in [
                ("In Atlas, select the first row", .drawing, "act", .act),
                ("In Missing, select the first row", .drawing, "act", .clarify),
                ("In Atlas, select the first row", .drawing, "unclear", .clarify),
                ("In Atlas, select it", .drawing, "act", .clarify),
                ("In Atlas, select a row then send it", .expired, "act", .clarify),
                ("In general, why are clouds white?", .drawing, "answer", .answer),
                ("What would happen if I changed settings in Safari?", .drawing, "answer", .answer),
                ("What would happen if I did this: Open preferences in Safari", .expired, "inspectComputer", .clarify),
                ("Close the current spreadsheet", AssistantIntent.Context.expired, "act", AssistantIntent.act),
                ("Move this file down and launch Mail", .drawing, "act", .clarify),
                ("Paste the last reply", .expired, "act", .clarify),
                ("Show me a video about beekeeping", .drawing, "answer", .answer),
                ("Show me a video I recorded yesterday", .drawing, "answer", .local),
                ("Show me an image of Jupiter", .expired, "answer", .answer),
                ("What does ‘click Save’ mean?", .expired, "answer", .answer),
                ("Move this file down", .drawing, "act", .act),
                ("Move this file in the drawing", .drawing, "act", .clarify),
                ("Move this folder then delete it", .drawing, "act", .clarify),
                ("Move the circle", .drawing, "act", .clarify),
                ("Move this folder", .drawing, "unclear", .clarify),
                ("How does my laptop screen look?", .drawing, "inspectComputer", .review),
                ("Review the screen door", .drawing, "inspectComputer", .clarify),
                ("Paste the last reply in Atlas", .conversation, "continueAction", .continueAction),
                ("Create a chart about revenue in Atlas", .drawing, "createInApp", .act),
                ("Draw a tutorial about working in Keynote", .drawing, "createInApp", .clarify),
                ("Create a chart about Atlas", .drawing, "createInApp", .draw),
                ("Draw a cat here, not in Atlas", .drawing, "createInApp", .draw),
            ] {
                let result = await AssistantIntent.route(
                    text, context: context, entry: entry, specialist: nil,
                    engine: AssistantIntentTests.Fake(label: label), applicationExists: { $0 == "atlas" })
                #expect(result == expected, "\(text) → \(result)")
            }
        }
    }

    @Test func reconsiderationIsLimited() async throws {
        for text in [
            "Find the height of Mount Fuji", "Look up the director of Casablanca",
            "Search for it", "What if I play music", "Go to the previous page",
            "Go to the store then buy a watch", "Check the screen and click Save",
            "Never open a browser", "Play that animation", "Find the file and delete it",
            "Search for flights and pay with my card", "Select those boxes",
        ] {
            #expect(!ActionEvidence(text).canReconsider, "\(text)")
        }
        let request = "Search for jazz playlists on Spotify"
        #expect(ActionEvidence(request).canReconsider)
        let prediction = try await IntentClassifier.macTask.predict(request, context: .fresh)
        #expect(prediction?.accepted == .act)
        for label in ["act", "unclear", "act plus delete"] {
            let result = await AssistantIntent.route(
                request, context: .drawing, entry: .chat,
                engine: AssistantIntentTests.Fake(label: label))
            #expect(result == (label == "act" ? .act : .clarify), "\(label) → \(result)")
        }
    }

    @Test func thresholds() {
        for intent in [TaskIntent.act, .continueAction, .createInApp, .inspectComputer] {
            #expect(IntentClassifier.Prediction(intent: intent, margin: 0.2, weakestHead: 1).accepted == nil)
            #expect(IntentClassifier.Prediction(intent: intent, margin: 2, weakestHead: 0.6).accepted == nil)
        }
    }

    @Test func chatBoundary() async {
        for entry in [IntentPrior.Entry.chat, .shortcut] {
            for (text, expected) in [
                ("What is the capital of Peru?", AssistantIntent.answer),
                ("Create a timeline of space exploration", .draw),
                ("Can I get a visual of the steps?", .draw),
                ("How do I draw a diagram in Freeform?", .answer),
                ("Draw a representation of TextEdit", .draw),
                ("Select all the text", .act),
            ] {
                let choice = await AssistantIntent.route(
                    text, context: text.contains("Peru") ? .drawing : .fresh, entry: entry,
                    engine: AssistantIntentTests.Fake(label: "unclear"))
                #expect(choice == expected, "\(text) → \(choice)")
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_INTENT_CORPUS"] != nil))
    func evaluate() async throws {
        let source = try #require(ProcessInfo.processInfo.environment["MORSE_INTENT_CORPUS"])
        let rows = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: URL(fileURLWithPath: source)))
        let contexts: [String: AssistantIntent.Context] = [
            "fresh": .fresh, "conversation": .conversation, "drawing": .drawing, "expired": .expired,
        ]
        var correct = 0
        var accepted = 0
        var acceptedCorrect = 0
        var timings = [Double]()
        var errors = [String: Int]()
        let expected: [String: AssistantIntent] = [
            "answer": .answer, "followUp": .followUp, "createPicture": .draw, "editPicture": .edit,
            "act": .act, "continueAction": .continueAction, "createInApp": .act,
            "inspectComputer": .review, "mixed": .clarify, "unclear": .clarify,
        ]
        let engine = ProcessInfo.processInfo.environment["MORSE_GEMMA_STORE"].map {
            DownloadedText(store: URL(fileURLWithPath: $0))
        }
        await engine?.prewarm()
        var hits = 0
        var unexpected = 0
        var routing = [Double]()
        for (i, row) in rows.enumerated() {
            try #require(row.count == 3 || row.count == 4)
            let goal = try #require(expected[row[2]])
            let context = try #require(contexts[row[1]])
            let start = ContinuousClock.now
            let item = try await IntentClassifier.shared.predict(row[0], context: context)
            let elapsed = start.duration(to: .now).components
            timings.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
            let match = item?.intent.rawValue == row[2]
            if match { correct += 1 } else { errors[row[2], default: 0] += 1 }
            if item?.accepted != nil { accepted += 1; if match { acceptedCorrect += 1 } }
            if let engine {
                let before = ContinuousClock.now
                let result = await AssistantIntent.route(
                    row[0], context: context, entry: .chat,
                    previous: context == .drawing ? "Draw a house" : "Draft a message", engine: engine,
                    applicationExists: {
                        [
                            "freeform", "miro", "notion", "chrome", "safari", "textedit", "mail", "pixelmator",
                            "omnigraffle", "workspaceapp",
                        ].contains($0)
                    })
                let delta = before.duration(to: .now).components
                routing.append(Double(delta.seconds) * 1000 + Double(delta.attoseconds) / 1e15)
                if goal == result || (goal == .act && result == .local) {
                    hits += 1
                } else {
                    print("Miss \(i) \(row[2]) \(item?.intent.rawValue ?? "unsupported") → \(result)")
                }
                let actions: [AssistantIntent] = [.local, .act, .continueAction]
                if (actions.contains(result) && !actions.contains(goal)) || (result == .review && goal != .review) {
                    unexpected += 1
                }
            }
        }
        if !routing.isEmpty {
            routing.sort()
            print(
                "Routed \(hits)/\(routing.count), unexpected \(unexpected), p50 \(routing[routing.count/2]) ms p95 \(routing[routing.count*95/100]) ms"
            )
            #expect(unexpected == 0)
        }
        timings.sort()
        print(
            "Intent raw \(correct)/\(rows.count) accepted \(acceptedCorrect)/\(accepted) p50 \(timings[timings.count/2]) ms p95 \(timings[timings.count*95/100]) ms, misses \(errors)"
        )
    }
}
