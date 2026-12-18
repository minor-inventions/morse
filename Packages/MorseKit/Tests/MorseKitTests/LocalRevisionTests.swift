import Foundation
import MorseCore
import MorseModels
import MorseSpeech
import Testing

@testable import MorseDictation

@Suite struct LocalRevisionTests {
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
