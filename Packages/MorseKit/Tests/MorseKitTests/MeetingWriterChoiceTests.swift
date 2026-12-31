import Foundation
import MorseModelCore
import Synchronization
import Testing

@testable import MorseMeetings
@testable import MorseModels
@testable import MorseShell

/// Which model writes a meeting's notes, and what happens when it can't. Made-up meetings and servers only.
@Suite @MainActor struct MeetingWriterChoiceTests {
    let library = MeetingLibrary(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    let fixture = ProviderFixture()
    static let old = "## Summary\nThe first notes."

    /// A transcribed meeting on disk, with a note the user said to themselves.
    func finished(notes: String? = old, started: Date = .now) throws -> Meeting {
        var meeting = Meeting(platform: .zoom, started: started)
        meeting.stage = .done
        meeting.transcript = [Said(start: 1, end: 2, speaker: "Priya", text: "We ship Friday.")]
        meeting.asides = [Said(start: 3, end: 4, speaker: "You", text: "SECRET-ASIDE")]
        meeting.notes = notes
        _ = try library.create(meeting)
        return meeting
    }

    func meetings(_ writers: @escaping @MainActor (Date) -> [NotesWriter] = { _ in [] }) -> Meetings {
        Meetings(
            library: library, defaults: fixture.defaults, transcriber: { { _ in "Hello there" } }, writers: writers)
    }

    func cloud(_ name: String = "Cloud", _ ask: @escaping NotesWriter.Ask) -> NotesWriter {
        NotesWriter(id: name, name: name, section: 240_000, excuse: { _ in "you were offline" }, ask: ask)
    }

    func local(_ model: MeetingNotesTests.Model) -> NotesWriter {
        NotesWriter(id: "local", name: "Gemma", engine: model)
    }

    var working: MeetingNotesTests.Model { MeetingNotesTests.Model { _ in MeetingNotesTests.reply } }

    @Test func aMeetingSaysWhoWroteItsNotes() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished(notes: nil)
        let notes = meetings { _ in [cloud("GPT-6.1 Terra") { _, _, _ in MeetingNotesTests.reply }] }
        await notes.addNotes(to: meeting.id)
        let saved = try #require(library.all().first)
        #expect(saved.writtenBy == "GPT-6.1 Terra")
        #expect(saved.fallback == nil)
        #expect(notes.all.first == saved)
    }

    @Test func whenTheCloudFailsThisMacWritesAndTheMeetingSaysSo() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished(notes: nil)
        let notes = meetings { _ in [cloud { _, _, _ in throw CleanupError.offline }, local(working)] }
        await notes.addNotes(to: meeting.id)
        let saved = try #require(library.all().first)
        #expect(saved.writtenBy == "Gemma")
        #expect(saved.fallback?.sentence == "Cloud couldn’t write these notes: you were offline.")
        #expect(saved.notes?.contains("We ship Friday.") == true)
    }

    @Test(arguments: ["", "I can’t help with that."]) func aReplyThatIsntNotesFallsBack(reply: String) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished(notes: nil)
        let notes = meetings { _ in [cloud { _, _, _ in reply }, local(working)] }
        await notes.addNotes(to: meeting.id)
        #expect(library.all().first?.writtenBy == "Gemma")
        #expect(library.all().first?.fallback != nil)
    }

    @Test func aFailureIsNamedEvenWithNothingOnThisMacToWrite() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished(notes: nil)
        let notes = meetings { _ in [cloud { _, _, _ in throw CleanupError.offline }] }
        await notes.addNotes(to: meeting.id)
        #expect(library.all().first?.notes == nil)
        #expect(library.all().first?.fallback?.from == "Cloud")
    }

    @Test func oneLocalModelStandingInForAnotherIsntNews() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished(notes: nil)
        let broken = MeetingNotesTests.Model { _ in "" }
        await broken.stopEarly()
        let notes = meetings { _ in [local(broken), NotesWriter(id: "apple", name: "Apple", engine: working)] }
        await notes.addNotes(to: meeting.id)
        #expect(library.all().first?.writtenBy == "Apple")
        #expect(library.all().first?.fallback == nil)
    }

    @Test func aCloudModelGetsTheWholeTranscriptOnce() async throws {
        let asked = Mutex<[String]>([])
        let writer = cloud { instructions, text, _ in
            asked.withLock { $0 += [instructions, text] }
            return MeetingNotesTests.reply
        }
        let hour = (0..<2_000).map {
            Said(start: Double($0), end: Double($0), speaker: "Priya", text: "Point number \($0)")
        }
        _ = try await MeetingNotes(writer: writer).write(hour)
        let all = asked.withLock { $0 }
        #expect(all.count == 2)
        #expect(all.first == MeetingNotes.write)
        #expect(all.last?.hasSuffix("Priya: Point number 1999") == true)
    }

    // MARK: Writing them again

    @Test func rewritingReplacesTheNotesTitleAndWriter() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        var meeting = try finished()
        meeting.fallback = .init(from: "Cloud", why: "you were offline")
        try library.folder(meeting.id).save(meeting)
        let notes = meetings()
        await notes.rewrite(meeting.id, with: cloud { _, _, _ in MeetingNotesTests.reply })?.value
        let saved = try #require(library.all().first)
        #expect(saved.title == "Friday launch" && saved.writtenBy == "Cloud" && saved.fallback == nil)
        #expect(notes.rewriting.isEmpty)
    }

    @Test func aFailedRewriteKeepsTheNotesAndTriesNobodyElse() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished()
        let spare = working
        let notes = meetings { _ in [local(spare)] }
        await notes.rewrite(meeting.id, with: cloud { _, _, _ in throw CleanupError.busy })?.value
        #expect(library.all().first == meeting)
        #expect(notes.all.first == meeting)
        #expect(notes.rewriteProblem[meeting.id] == "Cloud couldn’t write these notes: you were offline.")
        #expect(await spare.prompts.isEmpty)
        #expect(notes.rewriting.isEmpty)
    }

    /// Holds each reply until the test lets it go.
    actor Gate {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var arrivals: [CheckedContinuation<Void, Never>] = []
        func pass() async {
            arrivals.forEach { $0.resume() }
            arrivals = []
            await withCheckedContinuation { waiting.append($0) }
        }
        func arrived() async { if waiting.isEmpty { await withCheckedContinuation { arrivals.append($0) } } }
        func open() {
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    @Test func aCancelledRewriteKeepsTheNotes() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished()
        let (notes, gate) = (meetings(), Gate())
        let task = notes.rewrite(
            meeting.id,
            with: cloud { _, _, _ in
                await gate.pass()
                return MeetingNotesTests.reply
            })
        try #require(task != nil)
        await gate.arrived()
        #expect(notes.rewriting[meeting.id] == "Cloud")
        notes.cancelRewrite(meeting.id)
        #expect(notes.rewriting.isEmpty)
        await gate.open()
        await task?.value
        #expect(library.all().first == meeting)
        #expect(notes.rewriteProblem.isEmpty)
    }

    @Test func aResultForADeletedMeetingIsDropped() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished()
        let (notes, gate) = (meetings(), Gate())
        let task = notes.rewrite(
            meeting.id,
            with: cloud { _, _, _ in
                await gate.pass()
                return MeetingNotesTests.reply
            })
        try #require(task != nil)
        await gate.arrived()
        notes.delete(meeting.id)
        await gate.open()
        await task?.value
        #expect(library.all().isEmpty && notes.all.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.root.path).isEmpty)
    }

    @Test func aNewerRewriteWins() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished()
        let (notes, gate) = (meetings(), Gate())
        let slow = notes.rewrite(
            meeting.id,
            with: cloud("Slow") { _, _, _ in
                await gate.pass()
                return "Title: Late\n## Summary\nLate."
            })
        try #require(slow != nil)
        await gate.arrived()
        await notes.rewrite(meeting.id, with: cloud("Quick") { _, _, _ in MeetingNotesTests.reply })?.value
        await gate.open()
        await slow?.value
        #expect(library.all().first?.writtenBy == "Quick")
        #expect(library.all().first?.title == "Friday launch")
    }

    @Test func tryingAgainAndRewritingNeverOverlap() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished(notes: nil)
        let model = working
        let notes = meetings { _ in [local(model)] }
        notes.retry(meeting.id)
        #expect(notes.rewrite(meeting.id, with: cloud { _, _, _ in MeetingNotesTests.reply }) == nil)
        await notes.queue?.value
        #expect(library.all().first?.writtenBy == "Gemma")
        #expect(notes.writing == nil && notes.rewriting.isEmpty)
    }

    @Test func aMeetingFromBeforeWritersWereKeptStillLoads() throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try finished()
        let file = library.folder(meeting.id).url.appending(path: "meeting.json")
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(json["writtenBy"] == nil && json["fallback"] == nil)
        json["unknown"] = 1
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        #expect(library.all().first == meeting)
        #expect(library.all().first?.writtenBy == nil)
    }
}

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

    @Test func nothingIsSentWithoutAChoice() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(
            settings.selectCleanup(.openAI, model: "gpt-6-luna", address: settings.cleanup.address(for: .openAI)))
        #expect(settings.meetingWriters(started: .now).allSatisfy { $0.excuse == nil })
        #expect(sent.all.isEmpty)
    }

    @Test func aChosenModelGetsTheTranscriptAndNothingElse() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let meeting = try finished(notes: nil)
        let notes = meetings { settings.meetingWriters(started: $0) }
        await notes.addNotes(to: meeting.id)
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
    }

    @Test func aMeetingFromBeforeTheChoiceStaysOnThisMac() throws {
        let settings = try openAI(SummaryRequestTests.Sent())
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        #expect(settings.meetingWriters(started: .now - 60).allSatisfy { $0.excuse == nil })
        #expect(settings.meetingWriters(started: .now + 1).first?.name == "GPT-6.1 Terra")
        #expect(settings.meetingWriters(started: .now + 1).dropFirst().allSatisfy { $0.excuse == nil })
    }

    @Test func switchingBackWhileWritingSendsNothing() async throws {
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let writer = try #require(settings.meetingWriters(started: .now + 1).first)
        settings.selectSummary(.onThisMac)
        await #expect(throws: CancellationError.self) { try await writer.ask("R", "Priya: Hello", 100) }
        #expect(sent.all.isEmpty)
    }

    @Test func namingAModelForOneMeetingLeavesTheChoiceAlone() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let sent = SummaryRequestTests.Sent()
        let settings = try openAI(sent)
        let option = try #require(settings.rewriteOptions.first { $0.provider != nil })
        #expect(option.name == "GPT-6.1 Terra · OpenAI API")
        let meeting = try finished(started: .now - 86_400)
        let notes = meetings { settings.meetingWriters(started: $0) }
        await notes.rewrite(meeting.id, with: option.writer)?.value
        #expect(library.all().first?.title == "Launch")
        #expect(sent.all.count == 1)
        #expect(settings.summaryModel == .onThisMac)
    }

    @Test func theExcuseNeverRepeatsWhatTheServerSaid() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let settings = try openAI(SummaryRequestTests.Sent(), status: 500)
        try #require(settings.selectSummary(SummaryChoiceTests.terra(settings)))
        let writer = try #require(settings.meetingWriters(started: .now + 1).first)
        let excuse = try #require(writer.excuse)
        #expect(excuse(CleanupError.offline) == "you were offline")
        #expect(
            excuse(CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "Priya said"]))
                == "something went wrong")
    }
}
