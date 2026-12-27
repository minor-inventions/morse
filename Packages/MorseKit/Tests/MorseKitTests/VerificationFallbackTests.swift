import Testing

@testable import MorseShell

@Suite struct VerificationFallbackTests {
    @Test func verificationDeadlineCannotStartReview() {
        let text = "Filter unread in Mail"
        let prior = IntentPrior.choose(text, context: .fresh, entry: .chat)
        #expect(prior == .act)
        #expect(AssistantIntent.direct(text, context: .fresh, prior: prior) == nil)
        #expect(ActionEvidence(text).canReconsider)
        #expect(AssistantIntent.resolve(.act, text: text, context: .fresh, prior: prior) == .clarify)
        for route in [prior, .local, .clarify] {
            #expect(AssistantIntent.fallback(text, context: .fresh, prior: route, verifying: true) == .clarify)
        }
        #expect(AssistantIntent.fallback(text, context: .fresh, prior: prior, verifying: false) == .review)
    }
}
