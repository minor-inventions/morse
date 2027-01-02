import Foundation
import MorseModelCore
import MorseModels
import Testing

@testable import MorseMeetings

/// Writing the notes with a small model, and keeping meetings on disk.
struct MeetingNotesTests {
    /// Answers each request in turn, and keeps what it was sent.
    actor Model: LocalTextEngine {
        nonisolated let isInstalled = true
        var prompts: [(instructions: String, prompt: String)] = []
        let answer: @Sendable (String) -> String
        init(_ answer: @escaping @Sendable (String) -> String) { self.answer = answer }
        /// Every reply from here on runs into its limit, as Gemma's does: the text arrives, then it throws.
        func stopEarly() { cutsOff = true }
        private var cutsOff = false
        func prewarm() {}
        func generate(
            instructions: String, prompt: String, limit: Int, receive: @escaping @Sendable (String) throws -> Void
        ) throws {
            prompts.append((instructions, prompt))
            try receive(answer(instructions))
            if cutsOff { throw CleanupError.unusable }
        }
    }

    static let reply = "Title: Friday launch\n## Summary\nWe ship Friday.\n## To-dos\n- Priya: tell sales"

    func said(_ count: Int) -> [Said] {
        (0..<count).map { Said(start: Double($0), end: Double($0) + 1, speaker: "Priya", text: "Point number \($0)") }
    }

    @Test func aShortMeetingTakesOneRequest() async throws {
        let model = Model { _ in Self.reply }
        let written = try await MeetingNotes(engine: model).write(said(3))
        #expect(written?.title == "Friday launch")
        #expect(written?.notes == "## Summary\nWe ship Friday.\n## To-dos\n- Priya: tell sales")
        let sent = await model.prompts
        #expect(sent.count == 1)
        #expect(sent[0].prompt.hasPrefix("Priya: Point number 0\n"))
    }

    @Test func highlightsEmphasizeSpeechWithoutSendingPersonalNotes() async throws {
        let model = Model { _ in Self.reply }
        let marks = [
            MeetingHighlight(time: 0.5, note: "PRIVATE", emphasis: 0.25, line: 0),
            MeetingHighlight(time: 2.3, emphasis: 1, line: 2),
            MeetingHighlight(time: 2.7, note: "PRIVATE", emphasis: 0.25, line: 2),
        ]
        _ = try await MeetingNotes(engine: model).write(said(3), highlights: marks)
        let sent = try #require(await model.prompts.first)
        #expect(
            sent.prompt == """
                [highlight +] Priya: Point number 0
                Priya: Point number 1
                [highlight ++++] Priya: Point number 2
                """)
        #expect(!sent.instructions.contains("PRIVATE"))
        #expect(sent.instructions.contains("agreement"))
    }

    @Test func unmappedAndZeroWeightHighlightsLeaveThePromptAlone() async throws {
        let model = Model { _ in Self.reply }
        let marks = [
            MeetingHighlight(time: 0, note: "PRIVATE"),
            MeetingHighlight(time: 0.5, note: "PRIVATE", emphasis: 0, line: 0),
            MeetingHighlight(time: 22, note: "PRIVATE", line: 1),
        ]
        _ = try await MeetingNotes(engine: model).write(said(1), highlights: marks)
        let sent = try #require(await model.prompts.first)
        #expect(sent.instructions == MeetingNotes.write)
        #expect(sent.prompt == "Priya: Point number 0")
    }

    @Test func copiedEmphasisMarkersStayOutOfTheSharedPage() async throws {
        let model = Model { _ in "Title: [highlight +] Launch\n## Summary\n[highlight +] We ship Friday." }
        let written = try await MeetingNotes(engine: model).write(said(1), highlights: [.init(time: 0, line: 0)])
        #expect(written?.title == "Launch")
        #expect(written?.notes == "## Summary\nWe ship Friday.")
    }

    @Test func aLongMeetingIsCondensedFirstAndNoRequestIsTooBig() async throws {
        let model = Model { $0 == MeetingNotes.write ? Self.reply : "- shipped" }
        let written = try await MeetingNotes(engine: model, section: 500).write(said(200))
        #expect(written?.title == "Friday launch")
        let sent = await model.prompts
        #expect(sent.count > 5)
        #expect(sent.allSatisfy { $0.prompt.count <= 500 })
        #expect(sent.last?.instructions == MeetingNotes.write)
        #expect(sent.dropLast().contains { $0.prompt.contains("Point number 199") })
    }

    @Test func condensationPreservesEmphasisWithinTheRequestBudget() async throws {
        let model = Model { $0.hasPrefix(MeetingNotes.condense) ? "- [highlight ++] a point" : Self.reply }
        let marks = [MeetingHighlight(time: 179.5, note: "PRIVATE", emphasis: 0.5, line: 179)]
        _ = try await MeetingNotes(engine: model, section: 500).write(said(200), highlights: marks)
        let sent = await model.prompts
        let section = try #require(sent.first { $0.prompt.contains("[highlight ++] Priya: Point number 179") })
        #expect(section.instructions.contains("Keep the markers"))
        #expect(sent.last?.prompt.contains("[highlight ++]") == true)
        #expect(sent.allSatisfy { !$0.prompt.contains("PRIVATE") && !$0.instructions.contains("PRIVATE") })
        #expect(
            sent.allSatisfy {
                let original =
                    $0.instructions.hasPrefix(MeetingNotes.condense) ? MeetingNotes.condense : MeetingNotes.write
                return $0.prompt.count + $0.instructions.count <= 500 + original.count
            })
    }

    @Test func aModelThatWontBeBriefStillFinishes() async throws {
        let model = Model { $0 == MeetingNotes.write ? Self.reply : String(repeating: "word ", count: 100) }
        #expect(try await MeetingNotes(engine: model, section: 500).write(said(60)) != nil)
        #expect(await model.prompts.count < 10)
    }

    @Test func aReplyCutOffAtItsLimitKeepsItsWholeLines() async throws {
        let model = Model { $0 == MeetingNotes.write ? Self.reply + "\n- Sam: wri" : "- shipped\n- half a po" }
        await model.stopEarly()
        let written = try await MeetingNotes(engine: model, section: 500).write(said(60))
        #expect(written?.notes == "## Summary\nWe ship Friday.\n## To-dos\n- Priya: tell sales")
        let last = try #require(await model.prompts.last)
        #expect(last.prompt.contains("- shipped"))
        #expect(!last.prompt.contains("half a po"))
    }

    @Test func nothingSaidHasNoNotes() async throws {
        #expect(try await MeetingNotes(engine: Model { _ in Self.reply }).write([]) == nil)
    }

    @Test func aReplyWithoutATitleKeepsItsNotes() {
        #expect(MeetingNotes.read("## Summary\nHi") == .init(title: nil, notes: "## Summary\nHi"))
        #expect(MeetingNotes.read("**Title: Hi there**\n\n## Summary\nHi")?.title == "Hi there")
        #expect(MeetingNotes.read("  \n") == nil)
    }

    @Test func aMeetingIsKeptAsOneReadableFile() throws {
        let library = MeetingLibrary(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: library.root) }
        var meeting = Meeting(platform: .meet, started: Date(timeIntervalSince1970: 0))
        let folder = try library.create(meeting)
        #expect(!FileManager.default.fileExists(atPath: folder.notes.path))
        meeting.stage = .done
        meeting.seconds = 1_800
        meeting.notes = "## Summary\nWe ship Friday."
        meeting.transcript = [Said(start: 65, end: 70, speaker: "Priya", text: "Ship it.")]
        try folder.save(meeting)
        #expect(library.all() == [meeting])
        let text = try String(contentsOf: folder.notes, encoding: .utf8)
        #expect(text.hasPrefix("# Google Meet call\n"))
        #expect(text.contains("30 min\n\n## Summary\nWe ship Friday.\n\n## Transcript\n\n**Priya** (01:05): Ship it."))
        try library.delete(meeting.id)
        #expect(library.all().isEmpty)
    }
}

extension MeetingNotesTests {
    @Test func aMeetingIsNamedAfterItsAppUntilTheNotesNameIt() {
        #expect(Meeting(platform: .zoom, app: "zoom.us", started: .now).title == "Zoom call")
        #expect(Meeting(platform: nil, app: "Slack", started: .now).title == "Slack")
        #expect(Meeting(platform: nil, started: .now).title == "Meeting")
    }
}

extension MeetingNotes {
    init(engine: any LocalTextEngine, section: Int = 8_000) {
        self.init(writer: NotesWriter(id: "local", name: "Local", section: section, engine: engine))
    }
}
