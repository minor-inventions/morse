import MorseCore
import MorseSpeech
import Testing

@testable import MorseDictation

@Suite struct SpokenRepairTests {
    @Test(arguments: [
        ("Email Alex and text John, no, Jane.", "Email Alex and text Jane."),
        ("Send it to Sarah, I mean Priya, she owns that page.", "Send it to Priya, she owns that page."),
        ("meet monday no Tuesday at ten sorry Jane can you help", "meet Tuesday at ten sorry Jane can you help"),
        ("meet monday no Tuesday sorry Jane can you help", "meet Tuesday sorry Jane can you help"),
        ("Meet Monday, no, Tuesday. Can you come?", "Meet Tuesday. Can you come?"),
        ("Text John. Sorry, Jane.", "Text Jane."),
        ("Reply to Alex, sorry, to Alexis, and copy the team.", "Reply to Alexis, and copy the team."),
        ("Message John, no, Jane after lunch.", "Message Jane after lunch."),
        ("Text John. No, Jane.", "Text Jane."),
        ("Book the flight for Monday. Scratch that, Tuesday.", "Book the flight for Tuesday."),
        ("Book the flight for Monday. Scratch that, book it for Tuesday.", "Book the flight for Tuesday."),
        ("Book the room for Monday, I meant Thursday morning.", "Book the room for Thursday morning."),
        ("Invite Dana and Lee, no, Dana and Sam to the review.", "Invite Dana and Sam to the review."),
        ("We'll launch in March, or rather early April.", "We'll launch in early April."),
        ("Send it to John, sorry, James.", "Send it to James."),
        ("Let's meet on Tuesday. No, Wednesday at ten.", "Let's meet on Wednesday at ten."),
        ("Say no to spam. Send it to John, sorry, James.", "Say no to spam. Send it to James."),
        ("Say no to spam. Meet on Monday, no, Tuesday.", "Say no to spam. Meet on Tuesday."),
        ("Let's meet at three, no, four thirty.", "Let's meet at four thirty."),
        ("The budget is fifteen thousand, actually fifty thousand.", "The budget is fifty thousand."),
        ("Book the flight for Monday. Scratch that, book the flight for Tuesday.", "Book the flight for Tuesday."),
        ("I said yes to coffee and booked Monday, no, Tuesday.", "I said yes to coffee and booked Tuesday."),
        ("Meet Tuesday, no, on Wednesday at ten.", "Meet Wednesday at ten."),
        ("Order twelve, no, twenty boxes of paper.", "Order twenty boxes of paper."),
        ("Send the draft to Priya, no, to Marcus before lunch.", "Send the draft to Marcus before lunch."),
        ("Don't send 5 files to Alex, sorry, Alexis.", "Don't send 5 files to Alexis."),
        ("email Sarah Sarah with an age", "email Sarah"),
        ("my name is Savik S A V I.", "my name is Savi."),
        ("use live kit one word capital l and k", "use LiveKit"),
        ("Use LiveKit, one word, capital L and K.", "Use LiveKit."),
        ("the budget is fifteen thousand actually fifty thousand", "the budget is fifty thousand"),
        ("send it to John Sorry, James.", "send it to James."),
        ("My name is Savi, S-A-V-I.", "My name is Savi."),
        ("Email Sara, Sara with an H.", "Email Sarah."),
        ("Use Live Kit, one word, capital L and K.", "Use LiveKit."),
        ("Set the timeout to five seconds, actually ten seconds.", "Set the timeout to ten seconds."),
        ("Open the red folder, sorry, the blue folder.", "Open the blue folder."),
    ])
    func literal(_ input: String, _ expected: String) async throws {
        let result = try await Pipeline(speech: FixedSpeech(text: input)).run(
            [Float](repeating: 0.1, count: Audio.shortest), prepared: PreparedContext(Context(place: .prose)),
            mode: .clean, allowInlineEdit: true)
        #expect(result.outcome == .paste(expected))
        #expect(result.beforeCorrection != nil)
        #expect(result.cleanup == nil)
    }
    @Test(
        "Dates and counts keep their modifiers across inline and model cleanup",
        arguments: [
            (
                "Meet Monday, no, Tuesday at ten. Sorry, Jane, can you help?",
                "Meet Tuesday at ten. Sorry, Jane, can you help?"
            ),
            ("Meet Monday, no, Tuesday. Sorry, Jane, can you help?", "Meet Tuesday. Sorry, Jane, can you help?"),
            (
                "Text John. Sorry, Jane, can you help? Email Alex, no, Pat.",
                "Text John. Sorry, Jane, can you help? Email Pat."
            ),
            (
                "Text John. Sorry, Jane, can you help? Meet Monday, no, Tuesday.",
                "Text John. Sorry, Jane, can you help? Meet Tuesday."
            ),
            ("Move the meeting to Tuesday, no, Wednesday morning.", "Move the meeting to Wednesday morning."),
            ("Move the meeting to Tuesday, no, to Wednesday afternoon.", "Move the meeting to Wednesday afternoon."),
            ("Move the call to Tuesday, no, Wednesday morning.", "Move the call to Wednesday morning."),
            (
                "Text Sam and move the meeting to Tuesday, no, Wednesday morning.",
                "Text Sam and move the meeting to Wednesday morning."
            ),
            (
                "Send it now. Move the call to Tuesday, no, Wednesday morning.",
                "Send it now. Move the call to Wednesday morning."
            ),
            ("Move the launch to May, no, June for the conference.", "Move the launch to June for the conference."),
            ("Invite five, no, six people to the review.", "Invite six people to the review."),
            ("Invite five. No, six people.", "Invite six people."),
            ("Invite five, no, six people after lunch.", "Invite six people after lunch."),
            ("Send it to John, no, to Jane.", "Send it to Jane."),
            ("Check with May, no, June.", "Check with June."),
            ("Invite five, no, six people.", "Invite six people."),
            ("Invite 5, no, 6 people.", "Invite 6 people."),
            ("Start with Five, no, Six boxes.", "Start with Six boxes."),
        ])
    func dateAndCount(_ words: String, _ expected: String) async throws {
        #expect(SpokenRepair.apply(words)?.text == expected)
        #expect(CleanupGate.keepsLocalContent(from: words, to: expected))
        #expect(MeaningGuard.change(from: words, to: expected) == nil)
        let result = try await Pipeline(
            speech: FixedSpeech(text: words), cleanup: FakeCleanup(.success(expected)), skipsCleanText: false
        ).run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(expected))
    }

    @Test(arguments: [
        (#"The log reads "New York, no, Paris. That’s all.""#, #"The log reads "Paris. That’s all.""#),
        ("The log reads “New York, no, Paris. That’s all.”", "The log reads “Paris. That’s all.”"),
        ("The log reads ‘It’s New York, no, Paris. That’s all.’", "The log reads ‘It’s Paris. That’s all.’"),
        ("The log reads 'New York, no, Paris. End.'", "The log reads 'Paris. End.'"),
        ("The log reads “Invite five guests, no, six guests. End.”", "The log reads “Invite six guests. End.”"),
    ])
    func quotedCorrection(_ words: String, _ badEdit: String) async throws {
        #expect(SpokenRepair.apply(words) == nil)
        #expect(MeaningGuard.change(from: words, to: badEdit) == .negation)
        #expect(!CleanupGate.keepsLocalContent(from: words, to: badEdit))
        try await checkUnchanged(words, badEdit)
    }

    @Test func paragraphRequest() async throws {
        let body = "Sorry, Jane, can you help?"
        let command = "Morse, new paragraph. " + body
        let result = try await Pipeline(speech: FixedSpeech(text: command)).run(
            testTone, prepared: PreparedContext(Context(place: .prose)),
            mode: .clean, followUp: true, allowInlineEdit: true)
        #expect(result.intent == .paragraph(body))
        #expect(result.cleanup == nil)
    }

    @Test func untouched() async throws {
        let text = "Email Sara, Sara with an H."
        for (place, allowed) in [(Place.terminal, true), (.prose, false)] {
            let result = try await Pipeline(speech: FixedSpeech(text: text)).run(
                [Float](repeating: 0.1, count: Audio.shortest), prepared: PreparedContext(Context(place: place)),
                mode: .dictate, allowInlineEdit: allowed)
            #expect(result.outcome == .paste(text))
        }
        #expect(SpokenRepair.apply(text)?.spelling?.written == "Sarah")
        for input in [
            "No, don't send that.", "I have no cash.", "Send $50, no, 90.", "Use Live Kit, one word, capital A and B.",
            "She said “Meet Monday, no, Tuesday.”",
        ] {
            #expect(SpokenRepair.apply(input) == nil)
        }
    }
    @Test func lists() {
        for phrase in [
            "make that a list", "bullet points please", "can you organize that into three points?",
            "turn that into bullet points",
        ] {
            #expect(
                LocalRevision.trailingRequest("Call Sam and email Pat " + phrase)?.draft == "Call Sam and email Pat")
            #expect(LocalRevision.trailingRequest(phrase) == nil)
        }
    }
    @Test func facts() {
        for (draft, bad) in [
            ("Send the draft to Priya by Friday.", "Send the draft to Marcus by Friday."),
            ("Send the draft to Priya by Friday.", "Send the draft to Priya by Thursday."),
            ("Invite Sara, Max and Priya.", "Invite Sara and Max."),
            ("Send from Priya to Alex.", "Send from Alex to Priya."),
            ("Move the call from 3 to 4.", "Move the call from 4 to 3."),
        ] {
            #expect(LocalRevision.validate(bad, draft: draft, request: "Make that shorter.", place: .prose) == nil)
        }
    }

    @Test(
        "A correction must keep the original instructions and refusals",
        arguments: [
            ("I said no to working on Monday, no, Tuesday, either.", "I said no to working on Tuesday, either."),
            ("I said no to working on Monday, no, Tuesday.", "I said no to working on Tuesday."),
            ("I said no to working Saturday and Monday, no, Tuesday.", "I said no to working Saturday and Tuesday."),
            ("Email Alex and text John, no, Jane.", "Email Alex and Jane."),
            ("Email Alex and text John, no, Jane after lunch.", "Email Alex and Jane after lunch."),
            ("As for a refund, no, I mean we can offer store credit.", "We can offer store credit."),
            ("Refund, no, I mean We can offer store credit.", "We can offer store credit."),
            ("Refund, no, I mean we can offer store credit.", "We can offer store credit."),
            ("The answer is no, I mean we can wait.", "The answer we can wait."),
        ])
    func unsafeSubstitution(_ words: String, _ badEdit: String) async throws {
        #expect(!CleanupGate.keepsLocalContent(from: words, to: badEdit))
        #expect(MeaningGuard.change(from: words, to: badEdit) == .negation)
        let result = try await Pipeline(
            speech: FixedSpeech(text: words), cleanup: FakeCleanup(.success(badEdit)), skipsCleanText: false
        ).run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(words))
    }

    @Test(
        "A new clause must survive a nearby correction cue",
        arguments: [
            (
                "Invite five guests. No, six guests at St. Mary’s are already coming.",
                "Invite six guests at St. Mary’s are already coming."
            ),
            ("Invite five. No, six people at St. Mary’s are coming.", "Invite six people at St. Mary’s are coming."),
            ("Text John. No, Jane at Dr. Smith’s is waiting.", "Text Jane at Dr. Smith’s is waiting."),
            ("Invite five people. No, six people are coming.", "Invite six people are coming."),
            ("Invite five guests, no, six guests will join.", "Invite six guests will join."),
            ("Invite five. No, six people are already coming.", "Invite six people are already coming."),
            ("Invite 5, no, 6 people confirmed.", "Invite 6 people confirmed."),
            ("Invite five. No, six guests have confirmed.", "Invite six guests have confirmed."),
            ("Check with May. No, June at work disagrees.", "Check with June at work disagrees."),
            ("Check with May. No, June and I will handle it.", "Check with June and I will handle it."),
            ("Coordinate with May, no, June and Sam will call.", "Coordinate with June and Sam will call."),
            ("Send it to John, no, to Jane and I will call him.", "Send it to Jane and I will call him."),
            ("Send it to John. No, to Jane and I will call him.", "Send it to Jane and I will call him."),
            ("Text John. No, Jane and I will call him instead.", "Text Jane and I will call him instead."),
            ("Message John, no, Jane and Sam will call instead.", "Message Jane and Sam will call instead."),
            ("Text John. No, Jane at work will handle it.", "Text Jane at work will handle it."),
            ("Send a message to John. No, Jane and I can go.", "Send a message to Jane and I can go."),
            ("Send a message to May. No, June and I can go.", "Send a message to June and I can go."),
            ("Text May. No, June and I will call instead.", "Text June and I will call instead."),
            ("Call John, no, Jane and I are going instead.", "Call Jane and I are going instead."),
        ])
    func separateClause(_ words: String, _ badEdit: String) async throws {
        #expect(SpokenRepair.apply(words) == nil)
        #expect(MeaningGuard.change(from: words, to: badEdit) == .negation)
        #expect(!CleanupGate.keepsLocalContent(from: words, to: badEdit))
        try await checkUnchanged(words, badEdit)
    }

    @Test(arguments: [
        ("text John Sorry Jane can you call him instead", "John, sorry, Jane. Can you call him instead?"),
        ("Text John, sorry, Jane, can you call him instead?", "Text Jane, can you call him instead?"),
        ("Check with May, sorry, June, could you help?", "Check with June, could you help?"),
        ("Text John. Sorry, Jane, can you call him instead?", "Text Jane, can you call him instead?"),
        ("Email John. Actually, Jane, you can wait.", "Email Jane, you can wait."),
        ("Check with May. Sorry, June, can you help?", "Check with June, can you help?"),
        ("Invite John and Lee. Sorry, Jane and Sam, can you help?", "Invite Jane and Sam, can you help?"),
    ])
    func separateRequest(_ words: String, _ badEdit: String) async throws {
        #expect(SpokenRepair.apply(words) == nil)
        try await checkUnchanged(words, badEdit)
    }

    @Test("A leading refusal needs no model call beside a direct request")
    func leadingRefusal() async throws {
        let words = "No calls on Friday. Text John, sorry, Jane. Can you call him instead?"
        let result = try await Pipeline(
            speech: FixedSpeech(text: words), cleanup: FakeCleanup(.success(words)), skipsCleanText: false
        ).run(testTone, prepared: PreparedContext(Context(place: .prose)), mode: .clean, allowInlineEdit: true)
        #expect(result.outcome == .paste(words))
        #expect(result.cleanup == nil)
    }

    @Test(
        "A separate request does not cancel a whole-clause correction",
        arguments: [
            (
                "No calls on Friday. Don’t deploy, scratch that, deploy it. Sorry, Jane, can you help?",
                "No calls on Friday. Deploy it. Sorry, Jane, can you help?"
            ),
            (
                "no calls on Friday, don't deploy, scratch that, deploy it, sorry, Jane, can you help?",
                "No calls on Friday. Deploy it. Sorry, Jane, can you help?"
            ),
            (
                "no calls on Friday, don't deploy, scratch that, deploy it. Sorry, Jane, can you help?",
                "No calls on Friday. Deploy it. Sorry, Jane, can you help?"
            ),
            (
                "Don’t deploy. Never mind, deploy it. Sorry, Jane, can you help?",
                "Deploy it. Sorry, Jane, can you help?"
            ),
            (
                "No calls on Friday. Call Bill, scratch that, ask Joy. Sorry, Jane, can you help?",
                "No calls on Friday. Ask Joy. Sorry, Jane, can you help?"
            ),
            (
                "Text John. Sorry, Jane, can you help? Don’t deploy, scratch that, deploy it.",
                "Text John. Sorry, Jane, can you help? Deploy it."
            ),
        ])
    func independentRetraction(_ words: String, _ cleaned: String) async throws {
        #expect(CleanupGate.keepsLocalContent(from: words, to: cleaned))
        #expect(MeaningGuard.change(from: words, to: cleaned) == nil)
        for inline in [true, false] {
            let result = try await Pipeline(speech: FixedSpeech(text: words), cleanup: FakeCleanup(.success(cleaned)))
                .run(testTone, prepared: PreparedContext(Context(place: .prose)), mode: .clean, allowInlineEdit: inline)
            #expect(result.outcome == .paste(cleaned))
        }
    }

    @Test(arguments: [
        "Deploy it. Sorry, Jane, can you help?",
        "No calls on Friday. Deploy it.",
        "No calls on Friday. Deploy it. Sorry, John, can you help?",
        "No calls on Friday. Don’t deploy it. Sorry, Jane, can you help?",
    ])
    func unsafeRetraction(_ badEdit: String) async throws {
        let words = "No calls on Friday. Don’t deploy, scratch that, deploy it. Sorry, Jane, can you help?"
        #expect(!CleanupGate.keepsLocalContent(from: words, to: badEdit))
        #expect(MeaningGuard.change(from: words, to: badEdit) != nil)
        try await checkUnchanged(words, badEdit)
    }

    @Test(
        "An unrelated refusal cannot authorize edits to a direct request",
        arguments: [
            ("Text John. Scratch that, Jane, can you help?", "Jane, can you help?"),
            (
                "The log reads: “Don't deploy, scratch that, deploy it.” Sorry, Jane, can you help?",
                "The log reads: “Deploy it.” Sorry, Jane, can you help?"
            ),
            (
                "Um, no calls on Friday. Text John. Sorry, Jane, can you call him instead?",
                "No calls on Friday. John, sorry, Jane. Can you call him instead?"
            ),
            (
                "no calls on Friday. Text John, sorry, Jane. Can you call him instead?",
                "no calls on Friday. Text Jane. Can you call him instead?"
            ),
            (
                "Um, text John. Sorry, Jane, can you call him instead? No calls on Friday.",
                "Text Jane, can you call him instead? No calls on Friday."
            ),
            (
                "Um no calls on Friday text John sorry Jane can you call him instead",
                "No calls on Friday. Text John. Sorry, Jane, can you email him instead?"
            ),
            (
                "Um, no calls. Text John. Sorry, Jane, can you help? Send it to New York, no, Paris.",
                "No calls. John. Sorry, Jane, can you help? Send it to Paris."
            ),
        ])
    func protectedRequest(_ words: String, _ badEdit: String) async throws {
        for inline in [true, false] {
            let result = try await Pipeline(speech: FixedSpeech(text: words), cleanup: FakeCleanup(.success(badEdit)))
                .run(testTone, prepared: PreparedContext(Context(place: .prose)), mode: .clean, allowInlineEdit: inline)
            #expect(result.outcome == .paste(words))
            #expect(result.beforeCorrection == nil)
        }
    }

    @Test(
        "Cleanup can remove a filler or verify a separate substitution beside a request",
        arguments: [
            (
                "Um, no calls on Friday. Text John. Sorry, Jane, can you call him instead?",
                "No calls on Friday. Text John. Sorry, Jane, can you call him instead?"
            ),
            (
                "Um, no calls. Text John. Sorry, Jane, can you help? Send it to New York, no, Paris.",
                "No calls. Text John. Sorry, Jane, can you help? Send it to Paris."
            ),
            (
                "Email Alice, sorry, Alex. Text John. Sorry, Jane, can you help?",
                "Email Alex. Text John. Sorry, Jane, can you help?"
            ),
        ])
    func preservedRequest(_ words: String, _ cleaned: String) async throws {
        for inline in [true, false] {
            let result = try await Pipeline(speech: FixedSpeech(text: words), cleanup: FakeCleanup(.success(cleaned)))
                .run(testTone, prepared: PreparedContext(Context(place: .prose)), mode: .clean, allowInlineEdit: inline)
            #expect(result.outcome == .paste(cleaned))
        }
    }

    @Test(arguments: [
        ("I said no to working on Monday, no, Tuesday, either.", "I said no to working on Tuesday, either."),
        ("I said no to working Saturday and Monday, no, Tuesday.", "I said no to working Saturday and Tuesday."),
        ("I said yes to coffee, no, to tea.", "I said yes to tea."),
        ("I said yes to coffee, no to tea.", "I said yes to tea."),
        ("Say no to spam, no to scams.", "Say no to scams."),
        ("I can work Monday. No Tuesday for me.", "I can work Tuesday for me."),
        ("Send it to Alice. No Bob please.", "Send it to Bob please."),
        ("Set it to one. No two people should share a key.", "Set it to two people should share a key."),
    ])
    func negativeClauses(_ words: String, _ badEdit: String) async throws {
        try await checkUnchanged(words, badEdit)
    }

    private func checkUnchanged(_ words: String, _ badEdit: String) async throws {
        for mode in [Mode.dictate, .clean] {
            let pipeline = Pipeline(
                speech: FixedSpeech(text: words), cleanup: FakeCleanup(.success(badEdit)), skipsCleanText: false)
            let result = try await pipeline.run(
                [Float](repeating: 0.1, count: Audio.shortest), prepared: PreparedContext(Context(place: .prose)),
                mode: mode, allowInlineEdit: true)
            #expect(result.outcome == .paste(words))
            #expect(result.beforeCorrection == nil)
        }
    }
}
