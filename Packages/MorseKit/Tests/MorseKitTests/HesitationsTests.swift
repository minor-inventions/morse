import Testing

@testable import MorseText

@Suite struct HesitationsTests {
    @Test(
        "Ums and stutters go",
        arguments: [
            ("I think um one thing we could uh skip is this.", "I think one thing we could skip is this."),
            ("Um, so we ship Friday.", "So we ship Friday."),
            ("Um I guess we can.", "I guess we can."),
            ("Let me um explain the the rationale for this.", "Let me explain the rationale for this."),
            ("One thing, um, that matters.", "One thing, that matters."),
            ("We could wait, um.", "We could wait."),
            ("It was the, the plan.", "It was the plan."),
            ("It broke in the in the last build.", "It broke in the last build."),
            ("That's a a good start.", "That's a good start."),
            ("I was, um... thinking.", "I was, thinking."),
            ("Um, iPhone sales fell.", "iPhone sales fell."),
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
            "When I tried it, it worked.", "If it's up to you, you should decide.",
            "Whatever it was, it was expensive.", "If you can, you can join.",
            "We can wait if we have to, to be honest.", "Once you have it it works.",
            "We turn it on on Monday.", "In the The Hague office.", "I'll log in in the morning.",
            "We picked option A a week ago.",
            "It failed again and again and again.", "My, my.", "So \"um, no\" he said.",
            "It's very very good.", "Call five five five one two.", "Is it? It is.",
            "We won. We won.", "Use the 5 mm one.", "The umbrella hummed.", "This, this and this.", "",
        ])
    func keeps(said: String) {
        #expect(Hesitations.removed(from: said) == said)
    }
}
