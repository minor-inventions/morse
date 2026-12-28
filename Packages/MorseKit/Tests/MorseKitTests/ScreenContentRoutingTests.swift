import Testing

@testable import MorseShell

@Suite struct ScreenContentRoutingTests {
    @Test func generalAdviceDoesNotAuthorizeReview() {
        for text in [
            "What is the best way to clean my screen?", "How do I replace my laptop display?",
            "What cleaner should I use on my screen?", "Tell me how to protect my computer screen",
        ] {
            #expect(IntentPrior.surface(text) == nil)
            for entry in [IntentPrior.Entry.chat, .shortcut] {
                let prior = IntentPrior.choose(text, context: .fresh, entry: entry)
                #expect(AssistantIntent.direct(text, context: .fresh, entry: entry) == nil)
                #expect(AssistantIntent.resolve(nil, text: text, context: .fresh, prior: prior) == .answer)
                #expect(
                    AssistantIntent.resolve(.inspectComputer, text: text, context: .fresh, prior: prior) == .clarify)
            }
        }
    }

    @Test func visibleContentStillRoutesToReview() {
        for text in [
            "Review my computer screen", "What's on my screen?", "Describe my desktop",
            "What does my display show?", "Where is the export button on my screen?",
        ] {
            #expect(AssistantIntent.direct(text, context: .fresh, entry: .chat) == .review)
        }
        let text = "How does my laptop screen look?"
        #expect(AssistantIntent.resolve(.inspectComputer, text: text, context: .drawing, prior: .clarify) == .review)
    }
}
