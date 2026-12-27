import Foundation
import Testing

@testable import MorseCore
@testable import MorseDictation
@testable import MorseModels

@Suite struct MeaningGuardTests {
    @Test(
        "A reply that changes a number or a \"not\" is caught",
        arguments: [
            ("um don't deploy it yet", "Deploy it yet.", MeaningGuard.Change.negation),
            ("uh we should not merge this", "We should merge this.", .negation),
            ("um I can't make it", "I can make it.", .negation),
            ("so um it never fails", "So it fails.", .negation),
            ("um just merge it", "Don't just merge it.", .negation),
            ("uh run it on port 3000", "Run it on port 300.", .numbers),
            ("uh run it on port 3000", "Run it on port.", .numbers),
            ("um give it five retries", "Give it 50 retries.", .numbers),
            ("um send the the 2nd one", "Send the third one.", .numbers),
            ("um add 3 tests", "Add 3 tests and 2 mocks.", .numbers),
            // A correction allows dropping, never adding.
            ("at 3, no, at 4", "At 5.", .numbers),
            ("don't, scratch that, deploy", "Never deploy, don't.", .negation),
            ("Say no to spam. Meet on Monday, no, Tuesday.", "Say yes to spam. Meet on Tuesday.", .negation),
            ("Don't call Sam. Meet on Monday, no, Tuesday.", "Call Sam. Meet on Tuesday.", .negation),
            ("We have no time. Call John, sorry, James.", "We have time. Call James.", .negation),
            ("Don't ship on Friday, no, Monday.", "Ship on Friday, no, Monday.", .negation),
            ("Say no to spam. Call John, scratch that, call James.", "Call James.", .negation),
        ])
    func caught(said: String, cleaned: String, change: MeaningGuard.Change) {
        #expect(MeaningGuard.change(from: said, to: cleaned) == change)
    }

    @Test(
        "Everyday cleanup passes",
        arguments: [
            // Fillers and repeats cut, nothing else.
            ("um so I think we should we should ship it today", "I think we should ship it today."),
            // Number words and digits are the same number.
            ("um give it three retries", "Give it 3 retries."),
            ("uh it's on port eighty eighty", "It's on port 80 80."),
            ("um about twenty five percent", "About 25%."),
            ("um about three thousand two hundred users", "About 3,200 users."),
            ("uh the 1st one", "The first one."),
            ("uh the first one", "The 1st one."),
            ("um a hundred files", "100 files."),
            ("um meet at three", "Meet at 3:00."),
            ("um meet at three thirty", "Meet at 3:30."),
            ("um version 3.5", "Version 3.5."),
            // "Do not" → "don't" and other swaps keep the count.
            ("um we do not ship on fridays", "We don't ship on Fridays."),
            ("uh I cannot see it", "I can't see it."),
            ("um no no no that's wrong", "No, that's wrong."),
            // A correction: the number or "no" taken back goes.
            ("let's meet at 3, no, at 4", "Let's meet at 4."),
            ("Tuesday, no, Wednesday", "Wednesday."),
            ("Meet Monday, no, Tuesday. No calls on Friday.", "Meet Tuesday. No calls on Friday."),
            ("Meet Monday no Tuesday.", "Meet Tuesday."),
            (
                "We can start now. No calls on Friday. Meet Monday, no, no, Tuesday.",
                "We can start now. No calls on Friday. Meet Tuesday."
            ),
            ("Let's meet on Tuesday. No, Wednesday at ten.", "Let's meet on Wednesday at ten."),
            ("Say no to spam. Meet on Monday, no, Tuesday.", "Say no to spam. Meet on Tuesday."),
            ("Say no to the upgrade, scratch that, approve the upgrade.", "Approve the upgrade."),
            ("Say no to spam. Call John, scratch that, call James.", "Say no to spam. Call James."),
            ("don't deploy, scratch that, deploy it", "Deploy it."),
            // No numbers or negations at all.
            ("um hello there", "Hello there."),
        ])
    func passes(said: String, cleaned: String) {
        #expect(MeaningGuard.change(from: said, to: cleaned) == nil)
    }

    @Test(
        "Spoken numbers are read by value",
        arguments: [
            ("twenty five", [25]),
            ("eighty eighty", [80]),
            ("five six", [5, 6]),
            ("one hundred twenty", [120]),
            ("three thousand two hundred", [3200]),
            ("3,000 and 3000", [3000]),
            ("10am", [10]),
            ("3:30", [3, 30]),
            ("v2 and mp3", []),
        ] as [(String, [Int])])
    func numbers(text: String, values: [Int]) {
        #expect(MeaningGuard.numbers(in: text) == Set(values.map { Decimal($0) }))
    }

    @Test("Negations are counted, a run of one counted once")
    func negations() {
        #expect(MeaningGuard.negations(in: "I don't think it's not done") == 2)
        #expect(MeaningGuard.negations(in: "no no no") == 1)
        #expect(MeaningGuard.negations(in: "won’t") == 1)
        #expect(MeaningGuard.negations(in: "notice the knot") == 0)
    }
}

/// Replies with `reply`.
private struct Replies: Cleanup {
    let name = "Fake Model"
    let reply: String
    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String { reply }
}

@Suite struct MeaningGuardPipelineTests {
    @Test(
        "Both cleanup paths accept explicit substitutions",
        arguments: [
            (
                "Text John. Sorry, Jane, can you help? Send it to New York, no, Paris.",
                "Text John. Sorry, Jane, can you help? Send it to Paris."
            ),
            (
                "Send it to New York, no, Paris. Sorry, Jane, can you help?",
                "Send it to Paris. Sorry, Jane, can you help?"
            ),
            ("Check the guests' list. Send it to New York, no, Paris.", "Check the guests' list. Send it to Paris."),
            ("Invite five guests, no, six guests. Send the invitations.", "Invite six guests. Send the invitations."),
            (
                "Invite five guests, no, six guests after lunch! Please confirm.",
                "Invite six guests after lunch! Please confirm."
            ),
            ("Invite five guests, no, six guests after lunch.", "Invite six guests after lunch."),
            ("Send it to New York, no, Paris.", "Send it to Paris."),
            ("Stop. New York, no, Paris.", "Stop. Paris."),
            ("I said yes to coffee and booked Monday, no, Tuesday.", "I said yes to coffee and booked Tuesday."),
            ("Meet Monday, no, I mean Tuesday.", "Meet Tuesday."),
            ("Email Alex and text John, no, Jane.", "Email Alex and text Jane."),
            (
                "I said no to working on Monday. Meet Tuesday, no, Wednesday.",
                "I said no to working on Monday. Meet Wednesday."
            ),
            (
                "Don’t scratch that. Leave it alone. Meet Monday, no, Tuesday.",
                "Don’t scratch that. Leave it alone. Meet Tuesday."
            ),
        ])
    func explicitSubstitutions(said: String, cleaned: String) async throws {
        #expect(CleanupGate.keepsLocalContent(from: said, to: cleaned))
        let result = try await Pipeline(
            speech: FixedSpeech(text: said), cleanup: Replies(reply: cleaned), skipsCleanText: false
        ).run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(cleaned))
    }

    @Test(arguments: [
        "The label says “urgent”. ", "The label says ‘it’s urgent’. ", "The label says \"urgent\". ",
        "Read the label.\n", String(repeating: "Read the label. ", count: 130),
    ])
    func outsideInlineLimits(prefix: String) async throws {
        let said = prefix + "Send it to New York, no, Paris."
        #expect(SpokenRepair.apply(said) == nil)
        try await explicitSubstitutions(said: said, cleaned: prefix + "Send it to Paris.")
        #expect(MeaningGuard.change(from: said, to: "Send it to Paris.") == .negation)
    }

    @Test(
        "A correction cannot authorize rewriting a different refusal",
        arguments: [
            (
                "We can start now. No calls on Friday. Meet Monday, no, no, Tuesday.",
                "We can start now. Calls on Friday. Meet Tuesday."
            ),
            (
                "We can start now. No overtime. Accept no substitutions.",
                "We can start now. No overtime. Accept substitutions."
            ),
            (
                "Don’t scratch that. Leave it alone. Use the old template, actually the new template.",
                "Leave it alone. Use the old template, actually the new template."
            ),
            ("Stop. New York, no, Paris.", "Paris."),
            ("Don’t scratch that. Leave it alone.", "Leave it alone."),
            ("I never mind waiting. Come tomorrow.", "Waiting. Come tomorrow."),
            ("Don't deploy. Meet Monday, no, I mean Tuesday.", "Meet Tuesday."),
            ("Say no to spam. Email John, no, James.", "Don't call Sam. Email James."),
            ("Meet Monday, no, Tuesday. No calls on Friday.", "Meet Tuesday. Calls on Friday."),
            ("The answer is no, and meet Monday, actually Tuesday.", "The answer is yes, and meet Tuesday."),
        ])
    func unrelatedRefusals(said: String, cleaned: String) async throws {
        #expect(MeaningGuard.change(from: said, to: cleaned) == .negation)
        let result = try await Pipeline(
            speech: FixedSpeech(text: said), cleanup: Replies(reply: cleaned), skipsCleanText: false
        ).run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.changedMeaning) || result.cleanup == .failed(.unusable))
    }

    @Test("A cleanup that drops a \"don't\" is thrown away, and what was heard is pasted")
    func droppedNegation() async throws {
        let said = "um don't deploy it to production"
        let result = try await Pipeline(
            speech: FixedSpeech(text: said), cleanup: Replies(reply: "Deploy it to production.")
        )
        .run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste(said))
        #expect(result.cleanup == .failed(.changedMeaning))
    }

    @Test("A cleanup that keeps the meaning is pasted")
    func kept() async throws {
        let said = "um don't deploy it to port three thousand"
        let result = try await Pipeline(
            speech: FixedSpeech(text: said), cleanup: Replies(reply: "Don't deploy it to port 3000.")
        )
        .run(testTone, context: Context(), mode: .clean)
        #expect(result.outcome == .paste("Don't deploy it to port 3000."))
    }
}
