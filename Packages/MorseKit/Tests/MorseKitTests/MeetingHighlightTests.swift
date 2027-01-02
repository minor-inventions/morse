import Foundation
import Testing

@testable import MorseMeetings

struct MeetingHighlightTests {
    @Test func burstThenQuickNoteAndExpandKeepFirstTap() throws {
        var session = HighlightSession()
        var marks: [MeetingHighlight] = []
        session.apply(.tap, at: 10, to: &marks)
        session.apply(.tap, at: 10.3, to: &marks)
        let first = try #require(marks.first)
        #expect(first.emphasis > 0.25)
        session.apply(.quick, at: 11, to: &marks)
        session.draft = "Check with Priya"
        session.apply(.quick, at: 12, to: &marks)
        #expect(session.editor == .pad)
        session.apply(.tap, at: 15, to: &marks)
        session.apply(.save, at: 20, to: &marks)
        #expect(session.editor == .pad)
        #expect(session.draft.isEmpty)
        #expect(marks.map(\.time) == [10, 15])
        #expect(marks.map(\.note) == ["Check with Priya", ""])
        #expect(marks[0].id == first.id && marks[0].emphasis == first.emphasis)
    }

    @Test func stopSavesHiddenDraftAndClearsTheRecording() {
        var session = HighlightSession()
        var marks: [MeetingHighlight] = []
        session.apply(.quick, at: 0, to: &marks)
        session.draft = "Private"
        session.apply(.hide, at: 2, to: &marks)
        session.apply(.finish, at: 42, to: &marks)
        #expect(marks.map(\.time) == [0])
        #expect(marks.map(\.note) == ["Private"])
        #expect(session.editor == .closed && session.draft.isEmpty && session.draftTime == nil)
    }

    @Test func spokenNoteLinksToTheSameHighlightWithoutMovingPrivateSpeechIntoTheTranscript() throws {
        var meeting = Meeting(platform: nil, started: .now)
        var session = HighlightSession()
        let mark = try #require(session.apply(.tap, at: 10, to: &meeting.highlights))
        let spoken = try #require(session.apply(.voice, at: 12, to: &meeting.highlights))
        #expect(mark.id == spoken.id)
        meeting.timeline.startNote(at: 12, highlight: spoken.id)
        meeting.timeline.endNote(at: 16)
        meeting.timeline.startNote(at: 21)
        meeting.timeline.endNote(at: 24)
        meeting.asides = [
            Said(start: 12, end: 15, speaker: "You", text: "Private thought"),
            Said(start: 21, end: 23, speaker: "You", text: "Automatic aside"),
        ]
        let restored = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting))
        #expect(restored.voiceNotes(for: mark.id).map(\.text) == ["Private thought"])
        #expect(restored.highlights.count == 1 && restored.transcript.isEmpty)
        #expect(!restored.markdown.contains("Private thought"))
    }

    @Test func nearbyVoiceNotesKeepTheirOwnWordsAfterReload() throws {
        var meeting = Meeting(platform: .zoom, started: .now)
        let first = UUID()
        let second = UUID()
        meeting.timeline.startNote(at: 10, highlight: first)
        meeting.timeline.endNote(at: 12)
        meeting.timeline.startNote(at: 13, highlight: second)
        meeting.timeline.endNote(at: 15)
        let mic = [
            Said(start: 10, end: 12, speaker: "You", text: "First thought"),
            Said(start: 13, end: 15, speaker: "You", text: "Another idea"),
        ]
        meeting.asides = MeetingTranscript.asides(mic: mic, call: [], who: meeting.timeline)
        let restored = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting))
        #expect(restored.voiceNotes(for: first).map(\.text) == ["First thought"])
        #expect(restored.voiceNotes(for: second).map(\.text) == ["Another idea"])
    }

    @MainActor @Test func quickAndFloatingEditorsShareOneRecordingAndDraft() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = Meetings(
            library: MeetingLibrary(root: root), defaults: .standard,
            transcriber: { { _ in "" } }, writers: { _ in [] })
        app.quickNote()
        #expect(app.highlightEditor == .closed)
        app.recording = Meeting(platform: nil, started: .now)
        app.recording?.seconds = 5
        app.highlight()
        app.recording?.seconds = 6
        app.quickNote()
        app.highlightDraft = "Follow up"
        app.quickNote()
        #expect(app.highlightEditor == .pad && app.draftTime == 5)
        app.shrinkNotes()
        app.hideNotes()
        app.recording?.seconds = 30
        app.quickNote()
        #expect(app.highlightDraft == "Follow up")
        app.saveNote()
        #expect(app.highlightEditor == .closed)
        #expect(app.recording?.highlights.map(\.note) == ["Follow up"])
        app.quickNote()
        app.highlightDraft = "Second thought"
        app.hideNotes()
        app.highlightEvent(.finish)
        #expect(app.recording?.highlights.map(\.time) == [5, 30])
        #expect(app.highlightDraft.isEmpty && app.draftTime == nil)
    }

    @MainActor @Test func highlightsSurviveWriteUpAndEditsButStayOutOfTheFile() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = MeetingLibrary(root: root)
        var meeting = Meeting(platform: nil, started: .now)
        let old = try JSONEncoder().encode(meeting)
        #expect(try JSONDecoder().decode(Meeting.self, from: old).highlights.isEmpty)
        meeting.stage = .done
        meeting.transcript = [
            Said(start: 10, end: 14, speaker: "Maya", text: "Ship Friday."),
            Said(start: 14, end: 17, speaker: "Ben", text: "Moving on."),
        ]
        meeting.highlights = [MeetingHighlight(time: 15, note: "PRIVATE"), MeetingHighlight(time: 40)]
        meeting.resolveHighlights()
        let folder = try library.create(meeting)
        let stored = try #require(folder.load())
        #expect(stored.highlights.map(\.line) == [0, nil])
        let app = Meetings(library: library, defaults: .standard, transcriber: { { _ in "" } }, writers: { _ in [] })
        let id = meeting.id
        let mark = stored.highlights[0].id
        let edited = meeting.markdown + "\nPersonal edits made in Finder"
        try edited.write(to: folder.notes, atomically: true, encoding: .utf8)
        #expect(app.editHighlight(id, highlight: mark, note: "PRIVATE edit"))
        #expect(!app.editHighlight(id, highlight: mark, note: "Invalid", line: -1))
        #expect(app.editHighlight(id, highlight: mark, note: "PRIVATE edit", line: 1))
        #expect(folder.load()?.highlights.first?.line == 1)
        #expect(app.editHighlight(id, highlight: mark, note: "PRIVATE edit", line: 0))
        #expect(app.addHighlight(id, line: 1))
        #expect(!app.addHighlight(id, line: 1))
        #expect(!app.addHighlight(id, line: -1))
        #expect(folder.load()?.highlights.first(where: { $0.id == mark })?.note == "PRIVATE edit")
        #expect(try !String(contentsOf: folder.notes, encoding: .utf8).contains("PRIVATE"))
        #expect(app.removeHighlight(id, highlight: mark))
        #expect(folder.load()?.highlights.map(\.line) == [1, nil])
        #expect(try String(contentsOf: folder.notes, encoding: .utf8) == edited)
    }
}
