import MorseCore
import MorseSpeech
import Testing

@testable import MorseDictation

@Suite struct RetractionTests {
    @Test(
        "A take-back cannot leave a negation on the replacement or rewrite a quote",
        arguments: [
            (
                "Please don’t, don’t deploy, scratch that, deploy it, sorry, Jane, can you help?",
                "Please don’t deploy it, sorry, Jane, can you help?"
            ),
            ("The label says «no». Don’t deploy, scratch that, call her.", "The label says «no. Call her.»"),
            ("The label says “no”. Don’t deploy, scratch that, call her.", "The label says “no. Call her."),
            (
                "The notes say “wait” and “go”. Call John, scratch that, call Jane.",
                "The notes say “wait and go”. Call Jane."
            ),
            ("The sign reads “No, don’t deploy”, scratch that, deploy it.", "The sign reads “No”. Deploy it."),
            ("The label says “no”. Don’t deploy, scratch that, call her.", "The label says “no. Call her.”"),
            ("The label says “no”. Don’t deploy, scratch that, deploy it.", "The label says “no. Deploy it.”"),
            (#"The sign reads "No, don't deploy", scratch that, deploy it."#, #"The sign reads "No". Deploy it."#),
            ("The label says ‘no’. Don’t deploy, scratch that, call her.", "The label says ‘no. Call her.’"),
            ("The label says 'no'. Don't deploy, scratch that, call her.", "The label says 'no. Call her.'"),
            ("The sign reads “Stop, call John”, scratch that, call Jane.", "The sign reads “Stop”. Call Jane."),
            ("The note says “go”. Call John, scratch that, call Jane.", "The note says “go. Call Jane.”"),
            ("The note says “go”. Call John, scratch that, call Jane.", "The note says go. Call Jane."),
            ("The answer is no. Don't deploy, scratch that, deploy it.", "The answer is no deploy it."),
            ("the answer is no don't deploy scratch that deploy it", "The answer is no deploy it."),
            ("the answer is no don't deploy scratch that call her", "The answer is no. Call her."),
            ("the answer is no don't deploy scratch that deploy it", "Deploy it."),
            ("Please don't, don't deploy, scratch that, deploy it.", "Please don't deploy it."),
            ("Please don't. Don't deploy, scratch that, deploy it.", "Please don't deploy it."),
            (
                "Do not ever, do not deploy, scratch that, deploy it, sorry, Jane, can you help?",
                "Do not ever deploy it, sorry, Jane, can you help?"
            ),
            (
                "Call Bill, scratch that, ask Joy. The log reads: “Don’t deploy, scratch  that, deploy it”, sorry, Jane, can you help?",
                "Call Bill, scratch that, ask Joy. The log reads: “Deploy it”, sorry, Jane, can you help?"
            ),
            (
                "Call Bill, scratch that, ask Joy. The log reads: “Don’t deploy, scratch  that, deploy it”.",
                "Call Bill, scratch that, ask Joy. The log reads: “Deploy it”."
            ),
        ])
    func rejected(_ said: String, _ proposed: String) async throws {
        #expect(!CleanupGate.keepsLocalContent(from: said, to: proposed))
        #expect(MeaningGuard.change(from: said, to: proposed) != nil)
        try await checkPaste(said, proposed, expected: said)
    }

    @Test(
        "A separate sentence does not block a take-back",
        arguments: [
            (
                "The users' guide says «no». Don't deploy, scratch that, call her.",
                "The users' guide says «no». Call her."
            ),
            (
                "The notes say “wait” and “go”. Call John, scratch that, call Jane.",
                "The notes say “wait” and “go”. Call Jane."
            ),
            ("The label says “no”. Don’t deploy, scratch that, call her.", "The label says “no”. Call her."),
            ("The label says “no”. Don’t deploy, scratch that, deploy it.", "The label says “no.” Deploy it."),
            (#"The sign says "no". Don't deploy, scratch that, call her."#, "The sign says “no”. Call her."),
            (
                "The sign says ‘it’s closed’. Don’t deploy, scratch that, call her.",
                "The sign says ‘it’s closed’. Call her."
            ),
            ("The answer is no. Don't deploy, scratch that, deploy it.", "The answer is no. Deploy it."),
            ("The answer is no. Don't deploy. Scratch that, deploy it.", "The answer is no. Deploy it."),
            ("The answer is no. Don't deploy—scratch that, deploy it.", "The answer is no. Deploy it."),
            ("The answer is no. Don’t deploy—scratch that, deploy it.", "The answer is no. Deploy it."),
            ("the answer is no, don't deploy, scratch that, deploy it.", "The answer is no. Deploy it."),
            ("the answer is no don't deploy scratch that deploy it", "The answer is no. Deploy it."),
            ("Um, they said no! Do not deploy. Never mind, deploy it.", "They said no! Deploy it."),
            ("You said no? Don't deploy, scratch that, deploy it.", "You said no? Deploy it."),
            (
                "They said no. Don’t deploy, scratch that, deploy it. Sorry, Jane, can you help?",
                "They said no. Deploy it. Sorry, Jane, can you help?"
            ),
            (
                "Don't deploy, scratch that, deploy it. The note says \"scratch that\".",
                "Deploy it. The note says \"scratch that\"."
            ),
            (
                "Don't deploy, scratch that, deploy it. The note says “scratch that, never mind, scratch that, never mind”.",
                "Deploy it. The note says “scratch that, never mind, scratch that, never mind”."
            ),
            (
                "Don't deploy, scratch  that, deploy it. The note says “never mind”.",
                "Deploy it. The note says “never mind”."
            ),
            (
                "Don't deploy, scratch that, deploy it. Text John. Never  mind, Jane, can you help?",
                "Deploy it. Text John. Never  mind, Jane, can you help?"
            ),
            (
                "Don't deploy, scratch that, deploy it. Text John. Scratch that, Jane, can you help?",
                "Deploy it. Text John. Scratch that, Jane, can you help?"
            ),
        ])
    func accepted(_ said: String, _ proposed: String) async throws {
        #expect(CleanupGate.keepsLocalContent(from: said, to: proposed))
        #expect(MeaningGuard.change(from: said, to: proposed) == nil)
        try await checkPaste(said, proposed, expected: proposed)
    }

    private func checkPaste(_ said: String, _ proposed: String, expected: String) async throws {
        for inline in [true, false] {
            let result = try await Pipeline(speech: FixedSpeech(text: said), cleanup: FakeCleanup(.success(proposed)))
                .run(testTone, prepared: PreparedContext(Context(place: .prose)), mode: .clean, allowInlineEdit: inline)
            #expect(result.outcome == .paste(expected))
        }
    }
}
