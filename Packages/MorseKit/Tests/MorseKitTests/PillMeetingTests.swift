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

    @Test func oneToolbarAndInlineNotesSurviveStopCancellation() {
        let since = Date.now
        var current = Pill.Meet(.recording(since: since, .heard), opened: true)
        #expect(current.panel == .compact)
        current.quick = true
        #expect(current.panel == .typing)
        current = .init(.recording(since: since, .muted), opened: true, continuing: current)
        #expect(current.panel == .ready)
        current.stopping = true
        #expect(current.panel == .confirm)
        current = .init(.recording(since: since, .note), opened: true, continuing: current)
        #expect(current.panel == .confirm)
        current.stopping = false
        #expect(current.panel == .speaking)
        current = .init(.recording(since: since.addingTimeInterval(100), .heard), opened: true, continuing: current)
        #expect(current.panel == .compact)
    }

    @Test func onlyTheVoiceNoteNeedsMute() {
        let heard = Pill.Meet(.recording(since: .now, .heard), opened: true)
        let noting = Pill.Meet(.recording(since: .now, .note), opened: true)
        #expect(heard.actions == [.highlight, .quickNote, .stop])
        #expect(muted.actions == [.highlight, .quickNote, .addNote, .stop])
        #expect(noting.actions == [.highlight, .quickNote, .endNote, .stop])
        #expect(heard.primary == .highlight)
        #expect(muted.primary == .highlight)
        #expect(noting.primary == .endNote)
        for state in [Pill.Meet.State.offer("Zoom"), .starting, .writing, .ready("Review"), .failed("", opens: true)] {
            let controls = Pill.Meet(state, opened: true).actions
            #expect(!controls.contains(.highlight))
            #expect(!controls.contains(.quickNote))
        }
    }

    @Test func feedbackLeavesTheVoiceStateAndActionsInPlace() {
        var meet = muted
        meet.feedback = .highlighted(0.25)
        #expect(Pill.MeetAction.highlight.title == "Mark")
        #expect(meet.feedback?.words == "Marked")
        let once = meet
        meet.feedback = .highlighted(0.75)
        #expect(meet != once)
        #expect(meet.actions == muted.actions)
        #expect(meet.words == "You’re muted")
        meet.feedback = .saved
        #expect(meet.feedback?.words == "Note saved")
        #expect(meet.actions == muted.actions)
        meet.feedback = nil
        #expect(meet == muted)
    }

    @Test func aMuteChangeKeepsTheReactionInThisRecordingOnly() {
        let since = Date.now
        let mark = Pill.Meet.Feedback.highlighted(0.87)
        let live = Pill.Meet(.recording(since: since, .heard), opened: true, feedback: mark)
        let muted = Pill.Meet(.recording(since: since, .muted), opened: false, continuing: live)
        #expect(muted.feedback == mark && muted.opened)
        let other = Pill.Meet(.recording(since: since.addingTimeInterval(10), .heard), opened: true, continuing: muted)
        #expect(other.feedback == nil)
        #expect(Pill.Meet(.writing, opened: true, continuing: muted).feedback == nil)
    }

    @Test func anotherTapAtFullEmphasisRestartsTheReaction() {
        let at = Date.now
        let first = Pill.Meet.Feedback.highlighted(1, at: at)
        let next = Pill.Meet.Feedback.highlighted(1, at: at.addingTimeInterval(0.12))
        #expect(first != next)
        let peak = first.reaction(at: at.addingTimeInterval(0.15))
        #expect(peak.wide > 0.9 && peak.glance > 0.9)
        let pause = at.addingTimeInterval(0.46)
        let nod = first.reaction(at: pause)
        #expect(nod.nod > 0.9 && nod.relax == 1)
        let interrupted = Pill.Meet.Feedback.highlighted(1, at: pause, after: first)
        #expect(interrupted.reaction(at: pause) == nod)
        #expect(interrupted.reaction(at: pause.addingTimeInterval(1)) == .still)
        #expect(first.reaction(at: pause, reduced: true) == .still)
        #expect(Pill.Meet.Feedback.highlighted(0.25, at: at).reaction(at: pause) == .still)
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
            Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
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
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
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
            library: MeetingLibrary(root: root), defaults: defaults, transcribe: { _ in "" }, engines: { [] })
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
