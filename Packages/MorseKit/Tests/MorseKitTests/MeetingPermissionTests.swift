import Foundation
import MorseModelCore
import Synchronization
import Testing

@testable import MorseChatGPT
@testable import MorseMeetings
@testable import MorseModels
@testable import MorseShell
@testable import MorseSpeech

/// The choice, the account and the meeting together: what leaves the Mac, and when.
extension MeetingWriterChoiceTests {
    nonisolated static let page =
        #"data: {"choices":[{"delta":{"content":"Title: Launch\n## Summary\nFriday."},"finish_reason":"stop"}]}"#

    func openAI(_ sent: SummaryRequestTests.Sent, status: Int = 200) throws -> ProviderSettings {
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                sent.add($0)
                return (status, Self.page)
            })
        try settings.saveKey("key", for: .api(.openAI))
        return settings
    }

    /// The app's own wiring: the permission as a call starts, and who writes with it.
    func app(_ settings: ProviderSettings) -> Meetings {
        Meetings(
            library: library, defaults: fixture.defaults, transcriber: { { _ in "Hello there" } },
            grant: { settings.summary.grant }, writers: { settings.meetingWriters(grant: $0) })
    }

    /// A call that has just been recorded.
    func recorded(_ notes: Meetings, at now: Date = .now) throws -> Meeting.ID {
        let meeting = notes.begin(.zoom, at: now)
        let folder = try library.create(meeting)
        let loud = [Int16](repeating: 8_000, count: Utterances.rate).withUnsafeBytes { Data($0) }
        try loud.write(to: folder.call)
        try Data().write(to: folder.mic)
        return meeting.id
    }

    @Test func nothingIsSentWithoutAChoice() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(
            settings.selectCleanup(.openAI, model: "gpt-6-luna", address: settings.cleanup.address(for: .openAI)))
        let id = try recorded(app(settings))
        // The Mac's own models can't run here, so one stands in for them.
        let here = working
        let notes = meetings { settings.meetingWriters(grant: $0).filter { $0.provider != nil } + [local(here)] }
        await notes.writeUp(id)
        #expect(library.all().first?.writtenBy == "Gemma")
        #expect(sent.all.isEmpty)
    }

    @Test func aChosenModelGetsTheTranscriptAndNothingElse() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let meeting = try finished(notes: nil, grant: settings.summary.grant)
        await app(settings).addNotes(to: meeting.id)
        #expect(library.all().first?.writtenBy == "GPT-6.1 Terra")
        #expect(sent.all.count == 1)
        let messages = try #require(try sent.body()["messages"] as? [[String: String]])
        #expect(
            messages == [
                ["role": "system", "content": MeetingNotes.write],
                ["role": "user", "content": "Priya: We ship Friday."],
            ])
        let raw = String(decoding: try #require(sent.all.first?.httpBody), as: UTF8.self)
        #expect(!raw.contains("SECRET-ASIDE") && !raw.contains(library.root.path))
        #expect(!raw.contains(try #require(settings.summary.grant).uuidString))
    }

    @Test func earlierProviderPermissionCoversOnlySpeech() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let data = try #require(fixture.defaults.data(forKey: "meetingSummary"))
        var saved = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        saved.removeValue(forKey: "sharesHighlights")
        fixture.defaults.set(try JSONSerialization.data(withJSONObject: saved), forKey: "meetingSummary")
        let reopened = try openAI(sent)
        var meeting = try finished(notes: nil, grant: settings.summary.grant)
        meeting.highlights = [.init(time: 2, note: "SECRET-TYPED", line: 0)]
        try library.folder(meeting.id).save(meeting)
        await app(reopened).addNotes(to: meeting.id)
        let messages = try #require(try sent.body()["messages"] as? [[String: String]])
        #expect(messages.last?["content"] == "Priya: We ship Friday.")
        #expect(messages.first?["content"] == MeetingNotes.write)
    }

    @Test func summariesAndRewritesSendEmphasisButNoPersonalNotes() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        var meeting = try finished(notes: nil, grant: settings.summary.grant)
        meeting.highlights = [.init(time: 2, note: "SECRET-TYPED", emphasis: 1, line: 0)]
        try library.folder(meeting.id).save(meeting)
        let notes = app(settings)
        await notes.addNotes(to: meeting.id)
        let writer = try #require(settings.rewriteWriters.first { $0.provider != nil })
        await notes.rewrite(meeting.id, with: writer)?.value

        #expect(sent.all.count == 2)
        for request in sent.all {
            let raw = String(decoding: try #require(request.httpBody), as: UTF8.self)
            #expect(raw.contains("[highlight ++++] Priya: We ship Friday."))
            #expect(!raw.contains("SECRET-TYPED") && !raw.contains("SECRET-ASIDE"))
        }
        let saved = try #require(library.all().first)
        #expect(saved.highlights == meeting.highlights)
        #expect(!saved.markdown.contains("SECRET-TYPED") && !saved.markdown.contains("SECRET-ASIDE"))
    }

    @Test func permissionIsWhatTheMeetingWasRecordedWithWhateverTheClockSays() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        // Recorded before the choice, on a clock that was a day fast.
        let early = try recorded(app(settings), at: .now + 86_400)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        await app(settings).writeUp(early)
        #expect(sent.all.isEmpty)
        // Recorded after it, on a clock put back a day.
        let late = try recorded(app(settings), at: .now - 86_400)
        await app(settings).writeUp(late)
        #expect(sent.all.count == 1)
        #expect(library.all().first { $0.id == late }?.writtenBy == "GPT-6.1 Terra")
    }

    @Test func tryingAgainKeepsTheMeetingsOwnPermission() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let meeting = try finished(notes: nil, grant: settings.summary.grant)
        settings.selectSummary(.onThisMac)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let notes = app(settings)
        notes.retry(meeting.id)
        await notes.queue?.value
        #expect(sent.all.isEmpty, "turned off and on again since: a new permission")
        let next = try finished(notes: nil, grant: settings.summary.grant)
        let again = app(settings)
        again.retry(next.id)
        await again.queue?.value
        #expect(sent.all.count == 1)
    }

    @Test func aCallLeftByACrashKeepsItsPermission() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        let before = try recorded(app(settings))
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let after = try recorded(app(settings))
        let relaunched = fixture.reopen(
            http: ProviderTestHTTP {
                sent.add($0)
                return (200, Self.page)
            })
        let notes = app(relaunched)
        notes.resume()
        await notes.queue?.value
        #expect(sent.all.count == 1)
        #expect(library.all().first { $0.id == after }?.writtenBy == "GPT-6.1 Terra")
        #expect(library.all().first { $0.id == before }?.writtenBy != "GPT-6.1 Terra")
    }

    @Test func offAndOnAgainWhileARequestGetsReadySendsNothing() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let (settings, id) = try await renewingPlan(sent) { settings in
            guard let plan = settings.accounts.chatGPTIDs.first else { return }
            settings.selectSummary(.onThisMac)
            settings.selectSummary(.plan(plan, "gpt-6.1-terra"))
        }
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        let meeting = try finished(notes: nil, grant: settings.summary.grant)
        let notes = app(settings)
        await notes.addNotes(to: meeting.id)
        #expect(settings.summaryModel == .plan(id, "gpt-6.1-terra"))
        #expect(sent.all.isEmpty)
        #expect(notes.all.first?.fallback?.why == "it was turned off")
    }

    /// A plan whose sign-in has to be renewed first. `meanwhile` happens during that.
    func renewingPlan(
        _ sent: SummaryRequestTests.Sent, meanwhile: @escaping @MainActor @Sendable (ProviderSettings) -> Void
    ) async throws -> (ProviderSettings, UUID) {
        let auth = try ChatGPTFixture()
        let box = Held()
        let settings = fixture.reopen(
            http: SlowHTTP { request in
                let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                if body.contains("grant_type=refresh_token") {
                    await MainActor.run { if let settings = box.settings { meanwhile(settings) } }
                    return (
                        200,
                        #"{"access_token":"next","refresh_token":"rotated","token_type":"Bearer","expires_in":3600}"#
                    )
                }
                if request.url?.host == "auth.openai.com" { return try auth.respond(request, lifetime: 1) }
                sent.add(request)
                return (200, Self.planPage)
            })
        box.settings = settings
        return (settings, try await SummaryChoiceTests.plan(in: settings, auth))
    }

    @MainActor final class Held { weak var settings: ProviderSettings? }

    struct SlowHTTP: HTTP {
        let respond: @Sendable (URLRequest) async throws -> (Int, String)
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let (status, text) = try await respond(request)
            return (
                Data(text.utf8),
                HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            )
        }
    }

    nonisolated static let planPage = """
        data: {"type":"response.output_text.delta","delta":"Title: Launch\\n## Summary\\nFriday."}
        data: {"type":"response.completed"}
        """

    @Test func deletingAMeetingStopsTheRestOfItGoingOut() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let gate = Gate()
        let settings = fixture.reopen(
            http: SlowHTTP {
                sent.add($0)
                await gate.pass()
                return (200, Self.page)
            })
        try settings.saveKey("key", for: .api(.openAI))
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        var meeting = Meeting(platform: .zoom, started: .now)
        meeting.grant = settings.summary.grant
        meeting.stage = .done
        meeting.transcript = (0..<3).map {
            Said(start: Double($0), end: Double($0), speaker: "Priya", text: String(repeating: "word ", count: 40_000))
        }
        _ = try library.create(meeting)
        let notes = app(settings)
        let writing = Task { await notes.addNotes(to: meeting.id) }
        await gate.arrived()
        notes.delete(meeting.id)
        await gate.open()
        // Anything more it sends would wait here for good.
        let opener = Task {
            while !Task.isCancelled {
                await gate.open()
                await Task.yield()
            }
        }
        await writing.value
        opener.cancel()
        #expect(sent.all.count == 1)
    }

    @Test func deletingAMeetingWhileTheSignInRenewsSendsNothing() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        var notes: Meetings?
        let deleting = Deleting()
        let (settings, id) = try await renewingPlan(sent) { _ in deleting.now() }
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        let meeting = try finished(notes: nil, grant: settings.summary.grant)
        notes = app(settings)
        deleting.now = { notes?.delete(meeting.id) }
        await notes?.addNotes(to: meeting.id)
        #expect(sent.all.isEmpty)
        #expect(library.all().isEmpty)
    }

    @MainActor final class Deleting { var now: () -> Void = {} }

    @Test func aModelTheAccountNoLongerHasIsNamedAsThat() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let auth = try ChatGPTFixture()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                if $0.url?.host == "auth.openai.com" { return try auth.respond($0) }
                sent.add($0)
                return (200, Self.planPage)
            })
        let id = try await SummaryChoiceTests.plan(in: settings, auth)
        try #require(settings.selectSummary(.plan(id, "gpt-6.1-terra")))
        try await settings.load(.chatGPT(id)) { [.init(id: "other", name: "Other")] }
        let meeting = try finished(notes: nil, grant: settings.summary.grant)
        await app(settings).addNotes(to: meeting.id)
        #expect(sent.all.isEmpty)
        #expect(library.all().first?.fallback?.why == "that model isn’t available")
    }

    @Test func aMeetingWithoutPermissionOnlyHasTheModelsOnThisMac() throws {
        let settings = try openAI(SummaryRequestTests.Sent())
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        #expect(settings.meetingWriters(grant: nil).allSatisfy { $0.provider == nil })
        #expect(settings.meetingWriters(grant: UUID()).allSatisfy { $0.provider == nil })
        let writers = settings.meetingWriters(grant: settings.summary.grant)
        #expect(writers.first?.name == "GPT-6.1 Terra")
        #expect(writers.dropFirst().allSatisfy { $0.provider == nil })
        // The page asks about the meeting it shows, not the next one.
        let notes = meetings { $0 == nil ? [] : [cloud { _, _, _, _ in "" }] }
        var meeting = Meeting(platform: nil, started: .now)
        #expect(!notes.canWriteNotes(meeting))
        meeting.grant = UUID()
        #expect(notes.canWriteNotes(meeting))
    }

    @Test func switchingBackWhileWritingSendsNothing() async throws {
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let writer = try #require(settings.meetingWriters(grant: settings.summary.grant).first)
        settings.selectSummary(.onThisMac)
        await #expect(throws: CancellationError.self) { try await writer.ask("R", "Priya: Hello", 100) { true } }
        #expect(sent.all.isEmpty)
    }

    @Test func namingAModelForOneMeetingLeavesTheChoiceAlone() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        let writer = try #require(settings.rewriteWriters.first { $0.provider != nil })
        #expect(writer.title == "GPT-6.1 Terra · OpenAI API")
        let meeting = try finished(started: .now - 86_400)
        let notes = app(settings)
        await notes.rewrite(meeting.id, with: writer)?.value
        #expect(library.all().first?.title == "Launch")
        #expect(sent.all.count == 1)
        #expect(settings.summaryModel == .onThisMac)
    }

    @Test func twoChatGPTAccountsAreToldApart() async throws {
        let first = try ChatGPTFixture(client: "one", subject: "one")
        let second = try ChatGPTFixture(client: "two", subject: "two")
        let signingIn = Mutex(first)
        let settings = fixture.reopen(http: ProviderTestHTTP { try signingIn.withLock { $0 }.respond($0) })
        _ = try await SummaryChoiceTests.plan(in: settings, first)
        #expect(settings.rewriteWriters.compactMap(\.provider) == ["ChatGPT"])
        signingIn.withLock { $0 = second }
        _ = try await SummaryChoiceTests.plan(in: settings, second)
        let names = settings.accounts.chatGPTIDs.compactMap { settings.profile(.chatGPT($0))?.label }
        #expect(names.count == 2)
        #expect(settings.rewriteWriters.compactMap(\.provider) == names)
        #expect(Set(settings.rewriteWriters.map(\.title)).count == settings.rewriteWriters.count)
    }

    @Test func theReasonKeptNeverRepeatsWhatTheServerSaid() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = fixture.reopen(
            http: ProviderTestHTTP {
                sent.add($0)
                return (500, #"{"error":{"message":"Can't summarize: Priya: We ship Friday."}}"#)
            })
        try settings.saveKey("key", for: .api(.openAI))
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let meeting = try finished(notes: nil, grant: settings.summary.grant)
        await app(settings).addNotes(to: meeting.id)
        #expect(sent.all.count == 1)
        #expect(library.all().first?.fallback?.why == "it had a problem (error 500)")
        #expect(
            Meeting.Fallback(
                from: cloud { _, _, _, _ in "" },
                CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "Priya said"])
            ).why == "something went wrong")
        // OpenRouter's public lists can refuse too, so it isn't always the account.
        #expect(
            Meeting.Fallback(from: cloud { _, _, _, _ in "" }, CleanupError.server(403)).why
                == "it refused the request")
    }
}
