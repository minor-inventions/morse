import Foundation
import MorseModelCore
import Testing

@testable import MorseChatGPT
@testable import MorseMeetings
@testable import MorseModels
@testable import MorseShell
@testable import MorseSpeech

/// What a meeting's page asks about who writes summaries: when, what it says, and what each answer does.
extension MeetingWriterChoiceTests {
    static let terra = "gpt-6.1-terra"
    static let sonnet = "claude-sonnet-5-6"

    /// Answers sign-in, model lists and notes. `sent` gets everything but the sign-in.
    func offering(_ sent: SummaryRequestTests.Sent = .init(), _ auth: ChatGPTFixture? = nil) -> ProviderSettings {
        fixture.reopen(
            http: ProviderTestHTTP { request in
                if request.url?.host == "auth.openai.com", let auth { return try auth.respond(request) }
                sent.add(request)
                if request.httpMethod != "POST" {
                    return (200, #"{"data":[{"id":"claude-sonnet-5-6","display_name":"Claude Sonnet 5.6"}]}"#)
                }
                return (200, request.url?.path().hasSuffix("responses") == true ? Self.planPage : Self.page)
            })
    }

    /// An OpenAI key whose list has the recommended model.
    func withKey(_ sent: SummaryRequestTests.Sent = .init()) async throws -> ProviderSettings {
        let settings = offering(sent)
        try settings.saveKey("key", for: .api(.openAI))
        try await settings.load(.openAI) { [.init(id: Self.terra, name: "GPT-6.1 Terra")] }
        return settings
    }

    /// A meeting this Mac wrote.
    func writtenHere(_ change: (inout Meeting) -> Void = { _ in }) throws -> Meeting {
        var meeting = try finished()
        meeting.writtenBy = "Gemma 4 E2B"
        change(&meeting)
        try library.folder(meeting.id).save(meeting)
        return meeting
    }

    func offer(_ settings: ProviderSettings, _ meeting: Meeting, _ notes: Meetings) -> SummaryOffer? {
        let now = notes.all.first { $0.id == meeting.id } ?? meeting
        return settings.summaryQuestion(for: now, in: notes).flatMap(settings.summaryOffer)
    }

    @Test func theFirstCardNamesWhoGetsTheMeeting() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let auth = try ChatGPTFixture()
        let settings = offering(.init(), auth)
        let meeting = try writtenHere(), notes = app(settings)
        #expect(offer(settings, meeting, notes) == nil, "nothing connected")

        try settings.saveKey("key", for: .api(.anthropic))
        #expect(offer(settings, meeting, notes) == nil, "its list hasn't said it has the model")
        try await settings.load(.anthropic) { [.init(id: Self.sonnet, name: "Claude Sonnet 5.6")] }
        let claude = try #require(offer(settings, meeting, notes))
        #expect(claude.title == "See how Anthropic writes this one?")
        #expect(
            claude.text
                == "This sends Anthropic this meeting’s text, including people’s words, names and which lines you emphasized. Audio and private notes stay on this Mac."
        )
        #expect(claude.accept == "Try Claude Sonnet 5.6" && claude.decline == "No thanks")

        // ChatGPT goes first.
        let id = try await SummaryChoiceTests.plan(in: settings, auth)
        let plan = try #require(offer(settings, meeting, notes))
        #expect(plan.model == .plan(id, Self.terra) && plan.kind == .tryOne)
        #expect(plan.title == "See how ChatGPT writes this one?")
        #expect(plan.text.hasPrefix("This sends OpenAI this meeting’s text") && plan.text.hasSuffix("on this Mac."))
    }

    @Test func withTwoChatGPTAccountsBothCardsSayWhich() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let auth = try ChatGPTFixture()
        let settings = offering(.init(), auth)
        let first = try await SummaryChoiceTests.plan(in: settings, auth)
        let second = try await SummaryChoiceTests.plan(in: settings, auth)
        let meeting = try writtenHere(), notes = app(settings)
        let label = try #require(settings.profile(.chatGPT(first))?.label)
        #expect(offer(settings, meeting, notes)?.text.hasSuffix(" Uses ChatGPT account \(label).") == true)
        await notes.rewrite(meeting.id, with: settings.rewriteWriter(.plan(second, Self.terra)))?.value
        let other = try #require(settings.profile(.chatGPT(second))?.label)
        #expect(offer(settings, meeting, notes)?.text.hasSuffix(" Uses ChatGPT account \(other).") == true)
    }

    @Test func neitherCardShowsWhereItDoesntBelong() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        func asks(_ change: (inout Meeting) -> Void = { _ in }) throws -> Bool {
            let meeting = try writtenHere(change)
            return settings.summaryQuestion(for: meeting, in: app(settings)) != nil
        }
        #expect(try asks())
        #expect(try asks { $0.writtenBy = "Apple Intelligence" })
        #expect(try asks { $0.writtenBy = nil }, "written before Morse kept the name, so on this Mac")
        #expect(try !asks { $0.writtenBy = "GPT-6.1 Terra" })
        #expect(try !asks { $0.fallback = .init(from: "GPT-6.1 Terra", why: "you were offline") })
        #expect(try !asks { $0.transcript = [] })
        #expect(try !asks { $0.notes = nil })
        #expect(try !asks { $0.stage = .recorded })
    }

    @Test func neitherCardShowsDuringOrAfterAFailedRewrite() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        let meeting = try writtenHere(), notes = app(settings), gate = Gate()
        let slow = notes.rewrite(
            meeting.id,
            with: cloud { _, _, _, _ in
                await gate.pass()
                throw CleanupError.offline
            })
        #expect(settings.summaryQuestion(for: meeting, in: notes) == nil, "running")
        await gate.arrived()
        await gate.open()
        await slow?.value
        #expect(notes.rewriteProblem[meeting.id] != nil)
        #expect(settings.summaryQuestion(for: meeting, in: notes) == nil, "next to an error")
        notes.rewriteProblem = [:]
        #expect(settings.summaryQuestion(for: meeting, in: notes) != nil)
        notes.pending[meeting.id] = Task {}
        #expect(settings.summaryQuestion(for: meeting, in: notes) == nil, "waiting its turn")
    }

    @Test func tryingItSendsThisMeetingOnlyThenAsksAboutTheNext() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try await withKey(sent)
        let meeting = try writtenHere(), other = try writtenHere(), notes = app(settings)
        let first = try #require(offer(settings, meeting, notes))
        await notes.rewrite(meeting.id, with: settings.rewriteWriter(first.model))?.value
        #expect(sent.all.count == 1)
        #expect(settings.summaryModel == .onThisMac && settings.summary.grant == nil && !settings.summary.settled)

        let second = try #require(offer(settings, meeting, notes))
        #expect(second.kind == .keep(first.model))
        #expect(second.title == "Use GPT-6.1 Terra for future meetings?")
        #expect(second.text == settings.summaryConsent(first.model))
        #expect(
            second.text
                == "Morse will send OpenAI the text of future meetings, including people’s words, names and which lines you emphasized. Audio and private notes stay on this Mac. If OpenAI can’t write a summary, this Mac does.\n\nMeeting summaries use your saved key."
        )
        #expect(second.accept == "Use for future meetings" && second.decline == "Keep using this Mac")
        #expect(offer(settings, other, notes)?.kind == .tryOne, "this one is still this Mac's")

        // Left unanswered, it isn't a no: only the question about that meeting goes.
        let relaunched = app(settings)
        #expect(offer(settings, meeting, relaunched) == nil)
        #expect(offer(settings, other, relaunched)?.kind == .tryOne)
    }

    @Test func aLocalRewriteDoesntAskToKeepIt() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        let meeting = try writtenHere(), notes = app(settings)
        await notes.rewrite(meeting.id, with: settings.rewriteWriter(SummaryChoiceTests.terra(settings)))?.value
        await notes.rewrite(meeting.id, with: NotesWriter(id: "g", name: "Gemma 4 E2B", engine: working))?.value
        #expect(offer(settings, meeting, notes)?.kind == .tryOne)
    }

    @Test func usingItForFutureMeetingsLeavesEarlierOnesHere() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        let meeting = try writtenHere(), notes = app(settings)
        let before = notes.begin(.zoom)
        await notes.rewrite(meeting.id, with: settings.rewriteWriter(SummaryChoiceTests.terra(settings)))?.value
        let keep = try #require(offer(settings, meeting, notes))
        try #require(settings.selectSummary(keep.model))
        let grant = try #require(settings.summary.grant)
        #expect(notes.begin(.zoom).grant == grant)
        #expect(before.grant == nil && settings.meetingWriters(grant: before.grant).allSatisfy { $0.provider == nil })
        #expect(settings.summaryQuestion(for: meeting, in: notes) == nil)
    }

    @Test func aNoOrAChoiceEndsBothForGood() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        let meeting = try writtenHere(), other = try writtenHere(), notes = app(settings)
        await notes.rewrite(meeting.id, with: settings.rewriteWriter(SummaryChoiceTests.terra(settings)))?.value
        settings.summary.settle()
        for one in [meeting, other] { #expect(offer(settings, one, notes) == nil) }
        #expect(fixture.reopen().summaryQuestion(for: other, in: notes) == nil)
        #expect(settings.summaryModel == .onThisMac)

        // Picking one in Settings, then going back to this Mac, does the same.
        let picking = MeetingWriterChoiceTests()
        let chosen = try await picking.withKey()
        #expect(chosen.summaryQuestion(for: other, in: app(chosen)) != nil)
        try #require(chosen.selectSummary(SummaryChoiceTests.terra(chosen)))
        #expect(chosen.summaryQuestion(for: other, in: app(chosen)) == nil)
        chosen.selectSummary(.onThisMac)
        #expect(chosen.summaryQuestion(for: other, in: app(chosen)) == nil)
        #expect(picking.fixture.reopen().summaryQuestion(for: other, in: app(chosen)) == nil)
    }

    @Test func aModelThatCantBeUsedNowIsntOffered() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        let meeting = try writtenHere(), notes = app(settings)
        let before = try #require(settings.summaryQuestion(for: meeting, in: notes))
        #expect(settings.summaryOffer(before) != nil)
        settings.rejectKey(.api(.openAI))
        let after = try #require(settings.summaryQuestion(for: meeting, in: notes))
        #expect(after != before, "so the page looks again")
        #expect(settings.summaryOffer(after) == nil)
        await notes.rewrite(meeting.id, with: cloud { _, _, _, _ in MeetingNotesTests.reply })?.value
        #expect(offer(settings, meeting, notes) == nil)
    }

    @Test func redrawingAsksTheKeychainNothingAndMoreModelsAskNoMore() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        func reads(_ count: Int) async throws -> Int {
            let tests = MeetingWriterChoiceTests(), auth = try ChatGPTFixture()
            defer { try? FileManager.default.removeItem(at: tests.library.root) }
            let settings = tests.offering(.init(), auth)
            let models = (0..<count).map { "plan-\($0)" } + [Self.terra]
            _ = try await SummaryChoiceTests.plan(in: settings, auth, models: models)
            let meeting = try tests.writtenHere(), notes = tests.app(settings)
            let start = tests.fixture.keys.reads.withLock { $0 }
            let question = try #require(settings.summaryQuestion(for: meeting, in: notes))
            #expect(tests.fixture.keys.reads.withLock { $0 } == start)
            #expect(settings.summaryOffer(question) != nil)
            return tests.fixture.keys.reads.withLock { $0 } - start
        }
        let few = try await reads(1), many = try await reads(200)
        #expect(few == many)
    }

    @Test func aKeysListLoadsOnlyWhileTheCardCouldShow() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = offering(sent)
        for provider in [CleanupProvider.anthropic, .openAI, .gemini] {
            try settings.saveKey("key", for: .api(provider))
        }
        let meeting = try writtenHere(), notes = app(settings), visit = SummaryVisit()
        await visit.look(into: settings.summaryQuestion(for: meeting, in: notes), settings)
        #expect(sent.all.map(\.url?.host) == ["api.anthropic.com"], "the first one that has it is enough")
        #expect(sent.all.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
        #expect(offer(settings, meeting, notes)?.accept == "Try Claude Sonnet 5.6")
        await visit.look(into: settings.summaryQuestion(for: meeting, in: notes), settings)
        #expect(sent.all.count == 1)
        // After a no there's no question, so nothing to load for.
        settings.summary.settle()
        #expect(settings.summaryQuestion(for: meeting, in: notes) == nil)
    }
}
