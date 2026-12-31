import Foundation
import MorseModelCore
import Testing

@testable import MorseChatGPT
@testable import MorseMeetings
@testable import MorseModels
@testable import MorseShell

/// What a meeting's page asks providers for, and what its buttons do.
extension MeetingWriterChoiceTests {
    /// A signed-in ChatGPT account whose list hasn't loaded, as after a relaunch.
    func signedIn(_ settings: ProviderSettings, _ auth: ChatGPTFixture) async throws -> UUID {
        try await settings.accounts.providers.chatGPT.complete(auth.attempt, callback: auth.callback, returning: nil).id
    }

    @Test(arguments: [CleanupProvider.openAI, .anthropic])
    func aListThatWontLoadLeavesTheBuiltInModelToPick(_ provider: CleanupProvider) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent(), claude = provider == .anthropic
        let settings = fixture.reopen(
            http: ProviderTestHTTP { request in
                sent.add(request)
                if request.httpMethod != "POST" { return (500, "") }
                return (
                    200,
                    claude
                        ? SummaryRequestTests.claude.replacing(
                            "Title: Hi", with: #"Title: Launch\n## Summary\nFriday."#) : Self.page
                )
            })
        try settings.saveKey("key", for: .api(provider))
        let meeting = try writtenHere(), notes = app(settings), visit = SummaryVisit()
        await visit.look(into: settings.summaryQuestion(for: meeting, in: notes), settings)
        #expect(sent.all.count == 1 && settings.problem(.api(provider)) == "Can’t check right now")
        #expect(visit.offer(for: settings.summaryQuestion(for: meeting, in: notes)) == nil)
        let name = claude ? "Claude Sonnet 5.6" : "GPT-6.1 Terra"
        let writer = try #require(settings.rewriteWriters.first { $0.name == name })
        await notes.rewrite(meeting.id, with: writer)?.value
        #expect(notes.all.first?.writtenBy == name)

        settings.rejectKey(.api(provider))
        #expect(!settings.rewriteWriters.contains { $0.provider != nil }, "a rejected key still can't write")
    }

    @Test func eachListIsAskedForOnceAVisit() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent(), auth = try ChatGPTFixture()
        let settings = fixture.reopen(
            http: ProviderTestHTTP { request in
                if request.url?.host == "auth.openai.com" { return try auth.respond(request) }
                sent.add(request)
                guard request.url?.host == "api.anthropic.com" else { return (500, "") }
                return (200, #"{"data":[{"id":"claude-sonnet-5-6","display_name":"Claude Sonnet 5.6"}]}"#)
            })
        _ = try await signedIn(settings, auth)
        try settings.saveKey("key", for: .api(.anthropic))
        let meeting = try writtenHere(), notes = app(settings), visit = SummaryVisit()
        func asked(_ host: String) -> Int { sent.all.count { $0.url?.host == host } }
        func look(_ visit: SummaryVisit) async {
            await visit.look(into: settings.summaryQuestion(for: meeting, in: notes), settings)
        }
        await look(visit)
        #expect(asked("api.openai.com") == 1 && asked("api.anthropic.com") == 1)
        // The list that loaded changed the question, so the page looks again.
        await look(visit)
        #expect(asked("api.openai.com") == 1 && asked("api.anthropic.com") == 1)
        #expect(
            visit.offer(for: settings.summaryQuestion(for: meeting, in: notes))?.title
                == "See how Anthropic writes this one?")

        // Another key or account, or another visit, is a reason to ask again.
        try settings.saveKey("new", for: .api(.anthropic))
        await look(visit)
        #expect(asked("api.openai.com") == 2 && asked("api.anthropic.com") == 2)
        await look(SummaryVisit())
        #expect(asked("api.openai.com") == 3 && asked("api.anthropic.com") == 2)
    }

    private struct HeldHTTP: HTTP {
        let gate: Gate
        let sent: SummaryRequestTests.Sent
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            sent.add(request)
            await gate.pass()
            return (
                Data(#"{"data":[{"id":"claude-sonnet-5-6"}]}"#.utf8),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }
    }

    @Test func lookingAgainMidwayJoinsTheRequestAlreadyOut() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let gate = Gate(), sent = SummaryRequestTests.Sent()
        let settings = fixture.reopen(http: HeldHTTP(gate: gate, sent: sent))
        try settings.saveKey("key", for: .api(.anthropic))
        let meeting = try writtenHere(), notes = app(settings), visit = SummaryVisit()
        let question = try #require(settings.summaryQuestion(for: meeting, in: notes))
        let first = Task { await visit.look(into: question, settings) }
        await gate.arrived()
        first.cancel()
        let second = Task { await visit.look(into: question, settings) }
        for _ in 0..<20 { await Task.yield() }
        await gate.open()
        await first.value
        await second.value
        #expect(sent.all.count == 1)
        #expect(settings.hasCatalog(.anthropic))
        await visit.look(into: settings.summaryQuestion(for: meeting, in: notes), settings)
        // The list gave only an ID.
        #expect(
            visit.offer(for: settings.summaryQuestion(for: meeting, in: notes))?.accept == "Try Claude Sonnet 5.6")
    }

    @Test func noCardShowsBesideAnotherProblem() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        for change in [{ $0.cutShort = true }, { $0.missedCall = true }] as [(inout Meeting) -> Void] {
            let meeting = try writtenHere(change)
            #expect(settings.summaryQuestion(for: meeting, in: app(settings)) == nil)
        }
        let meeting = try writtenHere(), notes = app(settings)
        notes.problem = "Morse couldn’t delete that meeting."
        #expect(settings.summaryQuestion(for: meeting, in: notes) == nil)
        notes.dismissProblem()
        #expect(settings.summaryQuestion(for: meeting, in: notes) != nil)
    }

    @Test func aListWithOnlyAnIDStillGetsTheModelsName() async throws {
        let auth = try ChatGPTFixture(), settings = offering(.init(), auth)
        let id = try await SummaryChoiceTests.plan(in: settings, auth, models: [Self.terra, "gpt-next"])
        #expect(settings.label(.summary(.plan(id, Self.terra))) == "GPT-6.1 Terra")
        #expect(settings.label(.summary(.plan(id, "gpt-next"))) == "gpt-next")
        try settings.saveKey("key", for: .api(.openAI))
        try await settings.load(.openAI) { [.init(id: Self.terra, name: Self.terra)] }
        #expect(settings.label(.summary(SummaryChoiceTests.terra(settings))) == "GPT-6.1 Terra")
        try await settings.load(.openAI) { [.init(id: Self.terra, name: "Their name")] }
        #expect(settings.label(.summary(SummaryChoiceTests.terra(settings))) == "Their name")
    }

    @Test func theButtonsDoWhatTheySay() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try await withKey(sent)
        let other = try writtenHere { $0.transcript = [Said(start: 1, end: 2, speaker: "Sam", text: "OTHER-CALL")] }
        let meeting = try writtenHere(), notes = app(settings)
        let first = try #require(offer(settings, meeting, notes))
        guard case .rewriting(let task) = settings.accept(first, for: meeting.id, in: notes) else {
            Issue.record("Try didn't write it")
            return
        }
        await task.value
        #expect(sent.all.count == 1)
        let body = String(decoding: try #require(sent.all.first?.httpBody), as: UTF8.self)
        #expect(body.contains("We ship Friday.") && !body.contains("OTHER-CALL") && !body.contains("SECRET-ASIDE"))
        #expect(settings.summaryModel == .onThisMac && settings.summary.grant == nil && !settings.summary.settled)
        #expect(fixture.reopen().summaryModel == .onThisMac && notes.begin(.zoom).grant == nil)
        #expect(notes.all.first { $0.id == other.id } == other)

        let second = try #require(offer(settings, meeting, notes))
        guard case .keeping = settings.accept(second, for: meeting.id, in: notes) else {
            Issue.record("Use for future meetings didn't")
            return
        }
        #expect(sent.all.count == 1, "nothing is sent yet")
        #expect(settings.summaryModel == first.model)
        #expect(notes.begin(.zoom).grant == settings.summary.grant && settings.summary.grant != nil)
        #expect(fixture.reopen().summary.grant == settings.summary.grant)
        #expect(notes.all.allSatisfy { $0.grant == nil })
    }

    @Test(arguments: [false, true]) func eitherNoOutlivesARelaunch(afterTrying: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        let meeting = try writtenHere(), notes = app(settings)
        if afterTrying {
            await notes.rewrite(meeting.id, with: settings.rewriteWriter(SummaryChoiceTests.terra(settings)))?.value
        }
        #expect((offer(settings, meeting, notes)?.kind == .tryOne) == !afterTrying)
        settings.declineSummaryOffer()
        let relaunched = fixture.reopen()
        for one in [settings, relaunched] {
            #expect(try one.summaryQuestion(for: writtenHere(), in: notes) == nil)
            #expect(one.summaryModel == .onThisMac && one.summary.grant == nil)
        }
    }

    @Test func aModelPickedBeforeTheOfferExistedCountsAsAChoice() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try await withKey()
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        fixture.defaults.removeObject(forKey: "meetingSummarySettled")
        let updated = fixture.reopen()
        #expect(updated.summaryModel == SummaryChoiceTests.terra(updated))
        updated.selectSummary(.onThisMac)
        let meeting = try writtenHere()
        for one in [updated, fixture.reopen()] {
            #expect(one.summaryQuestion(for: meeting, in: app(one)) == nil)
        }
    }
}
