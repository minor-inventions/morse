import Foundation
import Testing

@testable import MorseMeetings
@testable import MorseShell

/// Meeting notes in the pill and the notch.
@MainActor
struct PillMeetingTests {
    let muted = Pill.Meet(.recording(since: .now, .muted), opened: false)

    @Test func theyTakeThePlaceOfMorseAtRestAndNothingElse() {
        let shown = Pill.meeting(muted)
        #expect(Pill(.idle, handsFree: false, hint: "⌥Space", meeting: muted) == shown)
        #expect(Pill(.idle, handsFree: false, blockedBy: "Terminal", meeting: muted) == shown)
        #expect(Pill(.listening, handsFree: false, meeting: muted) == .listening)
        #expect(Pill(.idle, handsFree: false, copied: "Hi", meeting: muted) == .copied("Hi", revision: false))
        #expect(SharedPill.shown(dictation: shown, session: .init(.idle), chatOpen: true) == .chat(.ready))
        #expect(SharedPill.shown(dictation: shown, session: .init(.idle)) == shown)
    }

    @Test func thePointerOpensThem() {
        var stage = PillStage()
        _ = stage.show(.meeting(muted))
        #expect(NotchFace(stage).opens)
        #expect(PillMood(NotchFace(stage)).awake == 0)
        _ = stage.hover(true)
        #expect(stage.meet?.opened == true)
        #expect(!NotchFace(stage).opens)
        _ = stage.hover(false)
        #expect(stage.meet?.opened == false)
    }

    @Test func aNoteNeedsTheButtonOnlyWhileMuted() {
        #expect(muted.actions == [.addNote, .stop])
        #expect(Pill.Meet(.recording(since: .now, .heard), opened: true).actions == [.stop])
        #expect(Pill.Meet(.recording(since: .now, .note), opened: true).actions == [.endNote])
    }

    @Test func theyFollowTheMeeting() throws {
        let suite = "PillMeetingTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let notes = Meetings(
            library: MeetingLibrary(root: root), defaults: defaults, transcribe: { _ in "" }, engine: { nil })
        #expect(Pill.Meet.State(notes) == nil)
        notes.notice = .init(meeting: UUID(), state: .failed)
        #expect(Pill.Meet.State(notes) == .failed("Couldn’t write your notes", opens: true))
        notes.notice?.state = .writing
        #expect(Pill.Meet.State(notes) == .writing)
        notes.watching = true
        notes.handle(.started(Call(platform: "zoom", bundleID: "us.zoom.xos")))
        #expect(Pill.Meet.State(notes) == .offer("Zoom call"))
    }
}
