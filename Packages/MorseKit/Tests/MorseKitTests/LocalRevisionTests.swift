import Foundation
import MorseCore
import MorseModels
import MorseSpeech
import Testing

@testable import MorseDictation

@Suite struct LocalRevisionTests {
    @Test func sameTake() async throws {
        let draft = "Check the release. Then update the notes."
        let request = "Can you turn that into bullet points?"
        let pipeline = Pipeline(speech: FixedSpeech(text: draft + " " + request))
        for (place, allowed) in [(Place.codeEditor, true), (.terminal, true), (.prose, false)] {
            let result = try await pipeline.run(
                [Float](repeating: 0.1, count: Audio.shortest),
                prepared: PreparedContext(Context(place: place)), mode: .dictate, followUp: true,
                allowInlineEdit: allowed)
            #expect(result.intent == nil)
            if place == .codeEditor {
                #expect(result.outcome == .paste(draft))
                #expect(result.inlineRequest == request)
            } else {
                #expect(result.inlineRequest == nil)
                #expect(result.outcome == .paste(draft + " " + request))
            }
        }
    }

    @Test(arguments: [
        "Can you turn that into bullet points?", "He asked. “Make that shorter.”",
        "Finish this. Can you turn that into bullet points and email it?",
        "Update this page. Can you make this button smaller?", "Can you turn that into bullet points? I can wait.",
    ])
    func leaveLiteral(_ input: String) {
        #expect(LocalRevision.trailingRequest(input) == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_EDITS"] == "1"))
    func inlineBullets() async throws {
        let engine = try #require(LocalTextModel.makeAppleEngine())
        let input =
            "I have a planning session this afternoon, and then I need to review the budget. Can you turn that into bullet points?"
        let pipeline = Pipeline(speech: FixedSpeech(text: input))
        let result = try await pipeline.run(
            [Float](repeating: 0.1, count: Audio.shortest),
            prepared: PreparedContext(Context(place: .codeEditor)), mode: .clean, allowInlineEdit: true)
        guard case .paste(let draft) = result.outcome, let request = result.inlineRequest else {
            Issue.record("Missing inline edit")
            return
        }
        let revised = try await LocalRevision.revise(draft, request: request, in: .codeEditor, engine: engine)
        #expect(revised?.split(separator: "\n").count == 2)
        #expect(revised?.localizedCaseInsensitiveContains("budget") == true)
    }

    @Test(arguments: [
        "Make that shorter.", "Could you make that sound more professional?",
        "Actually, move that meeting to Friday.", "Remove the last sentence.",
        "Turn that into bullet points.", "Morse, give the opening a warmer tone.",
    ])
    func edits(_ request: String) async throws {
        let pipeline = Pipeline(speech: FixedSpeech(text: request))
        let result = try await pipeline.run(
            [Float](repeating: 0.1, count: Audio.shortest),
            prepared: PreparedContext(Context()), mode: .clean, followUp: true)
        #expect(result.intent != nil)
        if case .failed = result.cleanup { Issue.record("Editing request went to cleanup") }
    }

    @Test(arguments: [
        "Morse is a voice app.", "Change this button to blue.", "Delete that file.",
        "Make this a reusable component.", "Please send the report.", "I think we should shorten that.",
        "What's the weather today?", "Rewrite this function in Swift.",
    ])
    func ordinary(_ phrase: String) {
        #expect(LocalRevision.request(phrase) == nil)
    }

    @Test func protectedContent() {
        let draft = "Do not run --force before 5."
        for bad in [
            "Run --force before 5.", "Do not run --force before 7.", "Do not run --dry-run before 5.",
            "Do not run --force before 5.\u{202E}", "KEEP", draft, "Here is a completely unrelated reply.",
        ] {
            #expect(LocalRevision.validate(bad, draft: draft, request: "Make that shorter", place: .codeEditor) == nil)
        }
    }

    @Test func deletion() async throws {
        let text = try await LocalRevision.revise(
            " Send the draft. Call me tomorrow.", request: "Remove the last sentence.", in: .prose, engine: nil)
        #expect(text == " Send the draft.")
        let empty = try await LocalRevision.revise(
            "Send the draft.", request: "Remove the last sentence.", in: .prose, engine: nil)
        #expect(empty == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORSE_LIVE_EDITS"] == "1"))
    func appleEdits() async throws {
        let engine = try #require(LocalTextModel.makeAppleEngine())
        for (draft, request, expected) in [
            ("Let's meet Thursday at three.", "Actually, move that meeting to Friday.", "Friday"),
            ("Hey, can you get me the report by Friday?", "Make that sound more professional.", "Friday"),
            (
                "We need to fix the sidebar, update the icons and ship the release.", "Turn that into bullet points.",
                "\n"
            ),
            ("I think that we should probably ship the update today.", "Make that shorter.", "ship"),
        ] {
            let result = try await LocalRevision.revise(draft, request: request, in: .prose, engine: engine)
            #expect(
                result?.localizedCaseInsensitiveContains(expected) == true,
                "Synthetic request \(request): \(result ?? "rejected")")
        }
    }
}
