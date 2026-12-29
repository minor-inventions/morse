import MorseText
import Testing

@testable import MorseDictation

@Suite struct SpokenFormattingTests {
    @Test(arguments: [
        ("Are you ready question mark?", "Are you ready?"),
        ("is it working Question Mark?", "Is it working?"),
        ("Are they still available question mark?", "Are they still available?"),
        ("First line new paragraph second line period.", "First line.\n\nSecond line."),
        ("are you ready? Question mark.", "Are you ready?"),
        ("Can we ship? question mark", "Can we ship?"),
        ("First line new paragraph, second line period.", "First line.\n\nSecond line."),
        ("thank you new paragraph see you tomorrow period", "Thank you.\n\nSee you tomorrow."),
        ("Build passed New paragraph. iPhone tests passed period.", "Build passed.\n\niPhone tests passed."),
    ])
    func pairedCues(_ input: String, _ expected: String) async throws {
        let pipeline = Pipeline(speech: FixedSpeech(text: input))
        for mode in [Mode.dictate, .clean] {
            let result = try await pipeline.run(
                testTone, prepared: PreparedContext(Context(place: .prose)), mode: mode, allowInlineEdit: true)
            #expect(result.outcome == .paste(expected))
            #expect(result.beforeCorrection == input)
            #expect(result.cleanup == nil)
        }
    }

    @Test(arguments: [
        "Are you using question mark?", "Is it a question mark?", "Are you ready question mark.",
        "Are you ready for a question mark?", "Is it called question mark?", "Can you type question mark?",
        "Are you “ready” question mark?", "Are you ready question mark question mark?",
        "Where is the question mark?", "Can you add question mark.", "What symbol ends a question? Question mark.",
        "Is this “the end”? Question mark.",
        "A new paragraph starts here.", "We should add a new paragraph about this period.",
        "Start a new paragraph then finish with a period.", "The change takes effect next billing period.",
        "Please insert new paragraph before closing period.", "Morse, new paragraph. Tell me about this period.",
        "Hello there new paragraph a note new paragraph next point period.",
        "Hello there new paragraphs next point period.", "Hello there new paragraph\nnext point period.",
    ])
    func literal(_ input: String) {
        #expect(SpokenFormatting.apply(input) == nil)
    }

    @Test(arguments: ["Can we ship? Question mark.", "Are you ready question mark?"])
    func restrictedContexts(_ input: String) async throws {
        let pipeline = Pipeline(speech: FixedSpeech(text: input))
        for place in Place.allCases {
            let result = try await pipeline.run(
                testTone, prepared: PreparedContext(Context(place: place)), mode: .dictate,
                allowInlineEdit: place != .prose)
            #expect(result.outcome == .paste(input))
            #expect(result.beforeCorrection == nil)
        }
    }
}
