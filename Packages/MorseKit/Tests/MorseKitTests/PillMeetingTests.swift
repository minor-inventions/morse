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
        #expect(muted.actions == [.stop, .addNote])
        #expect(muted.primary == .addNote)
        #expect(Pill.Meet(.recording(since: .now, .heard), opened: true).actions == [.stop])
        #expect(Pill.Meet(.recording(since: .now, .heard), opened: true).primary == nil)
        #expect(Pill.Meet(.recording(since: .now, .note), opened: true).actions == [.endNote])
    }

    @Test func mutingAgainAndAgainOpensThemOnce() {
        var seen = Pill.Meet.Seen()
        let since = Date.now
        let later = since.addingTimeInterval(60)
        let states: [(Pill.Meet.State, opens: Bool)] = [
            (.recording(since: since, .heard), true), (.recording(since: since, .muted), true),
            (.recording(since: since, .heard), false), (.recording(since: since, .muted), false),
            (.recording(since: since, .note), true), (.writing, true),
            // The next meeting starts over.
            (.recording(since: later, .muted), true),
        ]
        for (state, expected) in states {
            let opens = seen.opens(state)
            #expect(opens == expected, "\(state)")
        }
    }

    @Test func startModeSharesTheMeetingPreferences() throws {
        let suite = "PillMeetingTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let library = MeetingLibrary(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: library.root)
        }
        func load() -> Meetings {
            Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engine: { nil })
        }
        let notes = load()
        #expect(notes.startMode == .manual)
        notes.watching = true
        #expect(notes.startMode == .ask)
        notes.automatic = true
        #expect(notes.startMode == .automatic)
        notes.watching = false
        #expect(notes.startMode == .manual)
        for mode in [Meetings.Start.ask, .automatic, .manual] {
            notes.startMode = mode
            let restored = load()
            #expect(restored.startMode == mode)
            #expect(restored.watching == (mode != .manual))
            #expect(restored.automatic == (mode == .automatic))
        }
    }

    @Test func aRecordingCutShortIsNeverShownAsFinished() throws {
        let suite = "PillMeetingTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let library = MeetingLibrary(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: library.root)
        }
        var meeting = Meeting(platform: .zoom, started: .now)
        meeting.cutShort = true
        _ = try library.create(meeting)
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engine: { nil })
        notes.notice = .init(meeting: meeting.id, state: .ready)
        guard case .failed(_, opens: true) = Pill.Meet.State(notes) else {
            Issue.record("a check would say the notes are whole")
            return
        }
        #expect(meeting.markdown.contains("cut short"))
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
