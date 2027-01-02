import Foundation
import Testing
import os

@testable import MorseMeetings
@testable import MorseModels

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

    private struct Capture: MeetingCapture {
        let seconds: Double
        let heardCall = true
        let quietFor: Double = 0
        let failed = false
        func stop() {}
    }

    private func mutedRecording(at time: Double, automatic: Bool = false) throws -> (Meetings, MeetingFolder) {
        let (meeting, folder) = try saved(.recorded)
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
        notes.recording = meeting
        notes.live = Capture(seconds: time)
        notes.notesWhenMuted = automatic
        notes.observeCall((CallView(muted: true), []), at: time)
        return (notes, folder)
    }

    enum VoiceFinish: Sendable { case manual, unmute, unmuteAfterUnknown }

    @Test(arguments: [VoiceFinish.manual, .unmute, .unmuteAfterUnknown])
    func recoveryKnowsWhenTheVoiceNoteEnded(_ finish: VoiceFinish) throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (notes, folder) = try mutedRecording(at: 1)
        notes.startNote()
        #expect(notes.noting)
        if finish == .unmuteAfterUnknown {
            notes.live = Capture(seconds: 2)
            notes.observeCall(nil, at: 2)
            #expect(notes.noting)
        }
        notes.live = Capture(seconds: 3)
        if finish == .manual {
            notes.endNote()
        } else {
            notes.observeCall((CallView(muted: false), []), at: 3)
        }
        #expect(!notes.noting)

        // Recover before any periodic save or normal meeting shutdown.
        let restored = try #require(folder.load())
        let note = try #require(restored.timeline.notes?.last)
        #expect(note.end == 3)
        #expect(restored.timeline.place(from: 1, to: 1.5) == .note)
        #expect(restored.timeline.place(from: 3.1, to: 3.5) == (finish == .manual ? .nowhere : .call))
    }

    @Test(arguments: [true, false])
    func unmuteAfterAGapKeepsTheWholeVoiceNotePrivate(_ automatic: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (capture, folder) = try mutedRecording(at: 1, automatic: automatic)
        if !automatic { capture.startNote() }
        capture.live = Capture(seconds: 2)
        capture.observeCall(nil, at: 2)
        #expect(capture.noting)
        let duration = 10.0
        capture.live = Capture(seconds: duration)
        capture.observeCall((CallView(muted: false), []), at: duration)
        let meeting = try #require(folder.load())
        let rate = Utterances.rate
        var mic = [Int16](repeating: 0, count: rate * 8)
        mic += [Int16](repeating: 16_000, count: Int(duration * Double(rate)) - mic.count)
        mic += [Int16](repeating: 8_000, count: rate)
        try mic.withUnsafeBytes { Data($0) }.write(to: folder.mic)
        try Data().write(to: folder.call)
        let writer = MeetingNotesTests.Model { _ in MeetingNotesTests.reply }
        let notes = Meetings(
            library: library, defaults: defaults,
            transcribe: { samples in samples.contains { $0 > 0.4 } ? "Private thought" : "Public remark" },
            engines: { [writer] })
        await notes.writeUp(meeting.id)
        let saved = try #require(folder.load())
        #expect(saved.transcript.map(\.text) == ["Public remark"])
        #expect(saved.asides?.map(\.text) == ["Private thought"])
        #expect(!saved.markdown.contains("Private thought"))
        let request = try #require(await writer.prompts.first)
        #expect(request.prompt.contains("Public remark"))
        #expect(!request.prompt.contains("Private thought"))
    }

    @Test func recoveryKeepsConfirmedUnmuteAfterALostReadingWithoutAVoiceNote() throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (notes, folder) = try mutedRecording(at: 1)
        notes.live = Capture(seconds: 2)
        notes.observeCall(nil, at: 2)
        notes.live = Capture(seconds: 3)
        notes.observeCall((CallView(muted: false), []), at: 3)
        let loaded = try #require(folder.load())
        #expect(loaded.timeline.place(from: 3.1, to: 3.5) == .call)
    }

    @Test func audioLeftBesideASavedTranscriptIsDeleted() throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let folder = try saved(.done).folder
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
        notes.resume()
        #expect(!FileManager.default.fileExists(atPath: folder.call.path))
        #expect(!FileManager.default.fileExists(atPath: folder.mic.path))
        #expect(notes.all.count == 1)
    }

    @Test func aRecordingLeftByAQuitIsWrittenUp() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (meeting, folder) = try saved(.recorded)
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "Hello there" }, engines: { [] })
        await notes.writeUp(meeting.id)
        #expect(notes.all.first?.transcript.map(\.text) == ["Hello there"])
        #expect(folder.load()?.stage == .done)
        #expect(!FileManager.default.fileExists(atPath: folder.call.path))
    }

    @Test func theSpeechModelIsLetGoOnceTheTranscriptIsWritten() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        final class Model: Sendable {}
        weak var held: Model?
        let meeting = try saved(.recorded).meeting
        let notes = Meetings(
            library: library, defaults: defaults,
            transcriber: {
                let model = Model()
                held = model
                return { _ in withExtendedLifetime(model) { "Hello there" } }
            }, writers: { _ in [] })
        await notes.writeUp(meeting.id)
        #expect(notes.all.first?.transcript.count == 1)
        #expect(held == nil)
    }

    @Test func whenOneModelFailsTheNextWritesTheNotes() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try saved(.recorded).meeting
        let broken = MeetingNotesTests.Model { _ in "" }
        await broken.stopEarly()
        let working = MeetingNotesTests.Model { _ in MeetingNotesTests.reply }
        let notes = Meetings(
            library: library, defaults: defaults, transcribe: { _ in "Hello there" }, engines: { [broken, working] })
        await notes.writeUp(meeting.id)
        #expect(await broken.prompts.count == 1)
        #expect(notes.all.first?.title == "Friday launch")
        #expect(library.all().first?.notes?.contains("We ship Friday.") == true)
    }

    @Test(arguments: [true, false]) func theNoticeSaysHowTheNotesCameOut(works: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let meeting = try saved(.recorded).meeting
        let notes = Meetings(
            library: library, defaults: defaults,
            transcribe: { _ in
                guard works else { throw CocoaError(.fileReadUnknown) }
                return "Hello there"
            }, engines: { [] })
        notes.notice = .init(meeting: meeting.id)
        await notes.writeUp(meeting.id)
        notes.settleNotice(meeting.id)
        #expect(notes.notice?.state == (works ? .ready : .failed))
        notes.delete(meeting.id)
        #expect(notes.notice == nil)
    }

    @Test(arguments: [true, false])
    func quickNoteOpensThePadWhenVoiceIsUsingThePill(_ automatic: Bool) throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (notes, _) = try mutedRecording(at: 5, automatic: automatic)
        if !automatic { notes.startNote() }
        #expect(notes.noting)
        notes.quickNote()
        #expect(notes.highlightEditor == .pad)
        notes.highlightDraft = "Follow up"
        notes.live = Capture(seconds: 35)
        notes.observeCall((CallView(muted: false), []), at: 35)
        #expect(notes.highlightEditor == .pad)
        #expect(notes.highlightDraft == "Follow up" && notes.draftTime == 5)
    }

    @Test func aNewCallClearsTheLastOnesNotice() {
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
        notes.watching = true
        notes.notice = .init(meeting: UUID())
        notes.handle(.started(Call(platform: "zoom", bundleID: "us.zoom.xos")))
        #expect(notes.notice == nil)
        #expect(notes.offer != nil)
    }

    @Test func startingWithoutAskingWaitsForTheCallToBeJoined() async {
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
        let call = Call(platform: "meet", bundleID: "com.google.Chrome")
        notes.watching = true
        notes.handle(.started(call))
        #expect(await !notes.joins(call, every: .zero, inCall: { _ in true }), "off until the user turns it on")
        notes.automatic = true
        // In the lobby for the first two looks.
        let looks = OSAllocatedUnfairLock(initialState: 0)
        let joined = await notes.joins(call, every: .zero) { _ in
            looks.withLock { count in
                count += 1
                return count == 3
            }
        }
        #expect(joined)
        #expect(looks.withLock { $0 } == 3)
        #expect(notes.offer == call)
    }

    @Test func notNowStopsItFromStartingLater() async {
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
        let call = Call(platform: "zoom", bundleID: "us.zoom.xos")
        notes.watching = true
        notes.handle(.started(call))
        notes.automatic = true
        let joined = await notes.joins(call, every: .zero) { _ in
            await notes.dismissOffer()
            return true
        }
        #expect(!joined)
    }

    @Test(arguments: [true, false])
    func endingVoiceClearsAnEmptyInlineDraft(_ manual: Bool) throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (notes, _) = try mutedRecording(at: 5)
        notes.quickNote()
        notes.startNote()
        notes.live = Capture(seconds: 35)
        if manual { notes.endNote() } else { notes.observeCall((CallView(muted: false), []), at: 35) }
        #expect(notes.highlightEditor == .closed && notes.draftTime == nil)
        notes.quickNote()
        #expect(notes.highlightEditor == .quick && notes.draftTime == 35)
    }

    @Test func aCallTheUserSaidNoToOnlyAsksWhenItComesBack() {
        let notes = Meetings(library: library, defaults: defaults, transcribe: { _ in "" }, engines: { [] })
        let call = Call(platform: "zoom", bundleID: "us.zoom.xos")
        notes.watching = true
        notes.handle(.started(call))
        #expect(!notes.wasDeclined(call))
        notes.dismissOffer()
        notes.handle(.ended(call))
        #expect(notes.wasDeclined(call))
        #expect(!notes.wasDeclined(Call(platform: "meet", bundleID: "com.google.Chrome")))
        #expect(!notes.wasDeclined(call, now: .now + 601), "a later meeting starts by itself again")
        notes.handle(.started(call))
        #expect(notes.offer == call)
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
            }, engines: { [] })
        notes = made
        await made.writeUp(meeting.id)
        #expect(made.problem == nil)
        #expect(made.all.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @Test func aShortVoiceNoteTailNeverSharesAudioWithTheCall() async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let folder = try saved(.recorded).folder
        let rate = Utterances.rate
        let mic = [Int16](repeating: 16_000, count: rate / 5) + [Int16](repeating: 8_000, count: rate)
        try mic.withUnsafeBytes { Data($0) }.write(to: folder.mic)
        try Data().write(to: folder.call)
        var who = SpeakerTimeline()
        who.startNote(at: 0, highlight: UUID())
        who.endNote(at: 0.2)
        let writer = MeetingWriter(transcribe: { $0.contains { $0 > 0.4 } ? "Private" : "Public" })
        let written = try await writer.transcript(of: folder, who: who)
        #expect(written.said.map(\.text) == ["Public"])
        #expect(written.asides.map(\.text) == ["Private"])
    }

    @Test(arguments: [true, false]) func talkingThroughAMuteChangeIsSplitThere(noting: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let folder = try saved(.recorded).folder
        // Ten seconds without a pause, muted for the first four, with or without adding a note.
        let loud = [Int16](repeating: 8_000, count: Utterances.rate * 10).withUnsafeBytes { Data($0) }
        try loud.write(to: folder.mic)
        try Data().write(to: folder.call)
        var who = SpeakerTimeline()
        for second in 0...10 {
            who.add(CallView(muted: second < 4), speaking: [], at: Double(second))
        }
        if noting { who.startNote(at: 0) }
        let writer = MeetingWriter(transcribe: { "\(Double($0.count) / Double(Utterances.rate))" })
        let written = try await writer.transcript(of: folder, who: who)
        #expect(written.said.map(\.text) == ["6.5"])
        #expect(written.asides.map(\.text) == (noting ? ["3.5"] : []))
    }

    @Test func aMeetingSavedBeforeMutingWasReadStillLoads() throws {
        defer { try? FileManager.default.removeItem(at: library.root) }
        let id = UUID(uuidString: "9817D49D-7256-40EB-ACA2-540491CBB73B")!
        let folder = library.folder(id)
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let old = """
            {"platform":"zoom","title":"Zoom call","started":820000000,"missedCall":false,"seconds":60,
            "transcript":[{"speaker":"Priya","text":"Hello","start":1,"end":2}],"stage":"recorded",
            "timeline":{"people":[{"name":"Alex","isMe":true},{"name":"Priya","isMe":false}],
            "looks":[{"time":1,"names":["Priya"]}]},"id":"9817D49D-7256-40EB-ACA2-540491CBB73B",
            "people":[{"name":"Alex","isMe":true},{"name":"Priya","isMe":false}]}
            """
        try Data(old.utf8).write(to: folder.url.appending(path: "meeting.json"))
        let meeting = try #require(library.all().first)
        #expect(meeting.transcript.map(\.text) == ["Hello"])
        #expect(meeting.asides == nil)
        #expect(meeting.timeline.place(from: 0, to: 2) == .call)
    }
}

extension Meetings {
    /// The same `transcribe` for every meeting.
    convenience init(
        library: MeetingLibrary, defaults: UserDefaults, transcribe: @escaping Transcribe,
        engines: @escaping @MainActor () -> [any LocalTextEngine]
    ) {
        self.init(
            library: library, defaults: defaults, transcriber: { transcribe },
            writers: { _ in engines().enumerated().map { NotesWriter(id: "\($0)", name: "Local \($0)", engine: $1) } })
    }
}
