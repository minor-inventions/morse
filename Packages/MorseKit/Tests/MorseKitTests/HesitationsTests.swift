import Testing

@testable import MorseText

@Suite struct HesitationsTests {
    @Test(
        "Ums and stuttered little words go",
        arguments: [
            ("I think um one thing we could uh skip is this.", "I think one thing we could skip is this."),
            ("Um, so we ship Friday.", "So we ship Friday."),
            ("Um I guess we can.", "I guess we can."),
            ("Let me um explain the the rationale for for this.", "Let me explain the rationale for this."),
            ("One thing, um, that matters.", "One thing, that matters."),
            ("We could wait, um.", "We could wait."),
            ("It was the, the plan.", "It was the plan."),
            ("I was I was going to say it.", "I was going to say it."),
            ("The the plan. The plan works.", "The plan. The plan works."),
            ("Um.", ""), ("Hmm.", ""),
        ])
    func removes(said: String, written: String) {
        #expect(Hesitations.removed(from: said) == written)
    }

    @Test(
        "Answers, numbers and words meant twice stay",
        arguments: [
            "Uh-huh.", "Mm-hmm, yes.", "She works in the ER.", "I think that that works.", "He had had enough.",
            "No, no, no.",
            "It's very very good.", "Call five five five one two.", "Is it? It is.",
            "We won. We won.", "Use the 5 mm one.", "The umbrella hummed.", "This, this and this.", "",
        ])
    func keeps(said: String) {
        #expect(Hesitations.removed(from: said) == said)
    }
}
