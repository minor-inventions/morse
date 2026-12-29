import Foundation
import Testing

@testable import MorseMeetings

/// What happens to a recording after a quit, and when the user deletes it early.
@MainActor
struct MeetingLifecycleTests {
    let library = MeetingLibrary(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    let defaults = UserDefaults(suiteName: "MeetingLifecycleTests-\(UUID().uuidString)")!

    /// A meeting on disk with a second of speech-loud sound on the call's side.
    func saved(_ stage: Meeting.Stage) throws -> (meeting: Meeting, folder: MeetingFolder) {
        var meeting = Meeting(platform: .zoom, started: .now)
        meeting.stage = stage
        let folder = try library.create(meeting)
        let loud = [Int16](repeating: 8_000, count: Utterances.rate).withUnsafeBytes { Data($0) }
        try loud.write(to: folder.call)
        try Data().write(to: folder.mic)
        return (meeting, folder)
    }

    @Test func audioLeftBesideASavedTranscriptIsDeleted() throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let folder = try saved(.done).folder
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engine: { nil })
        notes.resume()
        #expect(!FileManager.default.fileExists(atPath: folder.call.path))
        #expect(!FileManager.default.fileExists(atPath: folder.mic.path))
        #expect(notes.all.count == 1)
    }

    @Test func aRecordingLeftByAQuitIsWrittenUp() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (meeting, folder) = try saved(.recorded)
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "Hello there" }, engine: { nil })
        await notes.writeUp(meeting.id)
        #expect(notes.all.first?.transcript.map(\.text) == ["Hello there"])
        #expect(folder.load()?.stage == .done)
        #expect(!FileManager.default.fileExists(atPath: folder.call.path))
    }

    @Test func deletingAMeetingWhileItIsWrittenUpIsNotAProblem() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try saved(.recorded).meeting
        let root = library.root
        var notes: Meetings?
        let made = Meetings(
            library: library, defaults: defaults,
            transcribe: { _ in
                await MainActor.run { notes?.delete(meeting.id) }
                throw CocoaError(.fileReadNoSuchFile)
            }, engine: { nil })
        notes = made
        await made.writeUp(meeting.id)
        #expect(made.problem == nil)
        #expect(made.all.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }
}
