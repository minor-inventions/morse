import Foundation
import Testing

@testable import MorseMeetings

/// Cutting the recording, putting both sides together, and deciding who said what.
struct MeetingTranscriptTests {
    func said(_ start: Double, _ end: Double, _ text: String, _ speaker: String = "Them") -> Said {
        Said(start: start, end: end, speaker: speaker, text: text)
    }

    func timeline(_ people: [Person], _ looks: [(Double, [String])] = []) -> SpeakerTimeline {
        var timeline = SpeakerTimeline()
        timeline.add(CallView(people: people), speaking: [], at: 0)
        for (time, names) in looks { timeline.add(CallView(people: people), speaking: names, at: time) }
        return timeline
    }

    let me = Person(name: "Alex", isMe: true), priya = Person(name: "Priya"), sam = Person(name: "Sam")

    @Test func inAOneToOneTheOtherPersonIsTheSpeaker() {
        #expect(timeline([me, priya]).speaker(from: 1, to: 2) == "Priya")
        // Not when nobody is known to be the user: either could be.
        #expect(timeline([Person(name: "Alex"), priya]).speaker(from: 1, to: 2) == nil)
        #expect(timeline([priya]).speaker(from: 1, to: 2) == nil)
    }

    @Test func theNameLitMostIsTheSpeaker() {
        let who = timeline([me, priya, sam], [(1, ["Priya"]), (2, ["Priya"]), (3, ["Priya", "Sam"]), (4, ["Sam"])])
        #expect(who.speaker(from: 1, to: 2) == "Priya")
        #expect(who.speaker(from: 4, to: 5) == "Sam")
        // Half and half isn't clear.
        #expect(who.speaker(from: 2, to: 4) == nil)
        #expect(who.speaker(from: 8, to: 9) == nil)
    }

    @Test func theUsersOwnRingNeverNamesTheOtherSide() {
        #expect(timeline([me, priya, sam], [(1, ["Alex"])]).speaker(from: 1, to: 2) == nil)
    }

    @Test func umsGoAndALineOfOnlyThemGoesWithThem() {
        let lines = MeetingWriter.tidied([
            said(0, 3, "So um we should ship it on Friday I think."), said(4, 5, "Um."), said(6, 7, "Uh-huh.", "You"),
        ])
        #expect(lines == [said(0, 3, "So we should ship it on Friday I think."), said(6, 7, "Uh-huh.", "You")])
    }

    @Test func answersStayWhole() {
        let answers = [
            "Uh huh.", "Uh uh", "Mm hmm.", "Um hmm.", "Hm, hmm.", "I asked them about Friday and she said uh uh.",
        ]
        let lines = [said(0, 3, "So um we should ship it on Friday I think.")] + answers.map { said(4, 5, $0) }
        #expect(
            MeetingWriter.tidied(lines).map(\.text) == ["So we should ship it on Friday I think."] + answers)
    }

    @Test func onlyEnglishLosesItsUms() {
        let german = said(0, 3, "Wir treffen uns um acht Uhr, um den Plan noch einmal zu besprechen.")
        let english = said(4, 7, "So um we should meet at eight to um go over the plan again.")
        #expect(
            MeetingWriter.tidied([german, english]).map(\.text)
                == [german.text, "So we should meet at eight to go over the plan again."])
        // Too short to tell alone, so it goes with the rest.
        #expect(MeetingWriter.tidied([german, german, said(8, 9, "Um acht.")]).last?.text == "Um acht.")
        // Short, but clearly German.
        let short = said(8, 9, "Treffen wir uns um acht?")
        #expect(MeetingWriter.tidied([english, english, short]).last?.text == short.text)
    }

    @Test func bothSidesComeTogetherInOrder() {
        let lines = MeetingTranscript.merge(
            mic: [said(4, 5, "Sounds good to me", "You")],
            call: [said(0, 1, "Let's ship"), said(1.5, 3, "on Friday."), said(6, 7, "Great.")],
            who: timeline([me, priya]))
        #expect(
            lines == [
                said(0, 3, "Let's ship on Friday.", "Priya"), said(4, 5, "Sounds good to me", "You"),
                said(6, 7, "Great.", "Priya"),
            ])
    }

    func muting(_ looks: [(Double, Bool?)]) -> SpeakerTimeline {
        var timeline = SpeakerTimeline()
        for (time, muted) in looks {
            timeline.add(CallView(people: [me, priya], muted: muted), speaking: [], at: time)
        }
        return timeline
    }

    @Test func whileMutedOnlyWhatYouAddAsANoteIsKept() {
        var who = muting([(0, false), (3, false), (10, true), (12, true), (16, true), (20, false), (21, false)])
        who.startNote(at: 13)
        who.endNote(at: 18)
        let call = [said(13, 18, "Okay so the budget is next")]
        let mic = [
            said(1, 3, "Hello everyone", "You"), said(10, 12, "Dinner is in the oven", "You"),
            said(14, 16, "Ask Sam about last year", "You"),
            // The call through the speakers isn't a note, however short.
            said(16, 16.4, "Okay", "You"), said(20, 21, "I agree with that", "You"),
        ]
        #expect(
            MeetingTranscript.merge(mic: mic, call: call, who: who).filter { $0.speaker == "You" }.map(\.text)
                == ["Hello everyone", "I agree with that"])
        #expect(MeetingTranscript.asides(mic: mic, call: call, who: who).map(\.text) == ["Ask Sam about last year"])
    }

    @Test func speechCountsAsSaidWhenMutingIsntClear() {
        #expect(muting([(1, nil), (2, nil)]).place(from: 1, to: 2) == .call)
        #expect(muting([(1, true)]).place(from: 30, to: 32) == .call)
        #expect(muting([(10, true), (11, false)]).place(from: 10.4, to: 11) == .call)
        #expect(muting([(10, true)]).place(from: 11, to: 11.3) == .nowhere)
    }

    @Test func aNoteStaysPrivateWhenTheCallIsHidden() {
        var who = muting([(10, true), (11, nil), (30, nil)])
        who.startNote(at: 11)
        // Never ended: a crash, say.
        #expect(who.place(from: 20, to: 22) == .note)
        // But not once the call is seen hearing the user.
        who.add(CallView(muted: false), speaking: [], at: 40)
        #expect(who.place(from: 40, to: 41) == .call)
    }

    @Test func aNoteStillOpenAtACrashStaysPrivateAfterALoad() throws {
        var meeting = Meeting(platform: .zoom, started: .now)
        meeting.timeline.add(CallView(muted: true), speaking: [], at: 10)
        meeting.timeline.startNote(at: 11)
        let loaded = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting))
        #expect(loaded.timeline.place(from: 28, to: 30) == .note)
    }

    @Test func yourOwnNotesStayOutOfTheSharedFile() {
        var meeting = Meeting(platform: .zoom, started: .now)
        meeting.asides = [said(1, 2, "Ask for a discount", "You")]
        #expect(!meeting.markdown.contains("discount"))
    }

    /// The rule itself is tested in Core.
    @Test func theCallHeardThroughTheMicIsDropped() {
        let call = [said(0, 3, "Let's ship the new build on Friday")]
        func kept(_ line: Said) -> Bool {
            MeetingTranscript.merge(mic: [line], call: call, who: SpeakerTimeline()).contains { $0.speaker == "You" }
        }
        #expect(!kept(said(0.2, 3.1, "let's ship the new bill on Friday", "You")))
        #expect(kept(said(3, 5, "I can't do Friday, Monday works", "You")))
        #expect(kept(said(30, 33, "let's ship the new build on Friday", "You")))
        #expect(kept(said(1, 2, "Friday?", "You")))
    }

    func pieces(_ levels: [Float]) -> [Range<Int>] {
        var cutter = Utterances()
        var pieces = levels.compactMap { cutter.add($0) }
        if let last = cutter.end() { pieces.append(last) }
        return pieces.map { $0.range.lowerBound / Utterances.frame..<$0.range.upperBound / Utterances.frame }
    }

    @Test func silenceHasNoPieces() { #expect(pieces(Array(repeating: 0.001, count: 500)).isEmpty) }

    @Test func aPauseEndsAPiece() {
        let quiet = [Float](repeating: 0, count: 10), loud = [Float](repeating: 0.1, count: 20)
        #expect(pieces(quiet + loud + quiet + loud + quiet) == [8..<32, 38..<62])
        // A short breath doesn't.
        #expect(pieces(loud + [0, 0, 0] + loud + quiet) == [0..<45])
    }

    @Test func aLongSpeechIsCutWhereItIsQuietest() {
        var levels = [Float](repeating: 0.1, count: 400)
        levels[200] = 0.01
        #expect(pieces(levels) == [0..<200, 198..<400])
    }

    @Test func longSpeechKeepsSampleTimesAcrossSeveralCutsAndFlushesOnce() {
        var cutter = Utterances()
        var pieces = (0..<600).compactMap { cutter.add($0.isMultiple(of: 200) ? 0.006 : 0.1)?.range }
        if let last = cutter.end() { pieces.append(last.range) }
        #expect(pieces == [0..<320_000, 316_800..<640_000, 636_800..<960_000])
        let repeated = cutter.end()
        #expect(repeated == nil)
    }

    @Test func aRecordingIsReadBackAtItsTimes() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "call.pcm")
        let quiet = [Int16](repeating: 0, count: 16_000 * 2), loud = [Int16](repeating: 3_000, count: 16_000)
        try (quiet + loud + quiet).withUnsafeBytes { try Data($0).write(to: file) }
        let lines = try await MeetingWriter { "\($0.count / 1_600) frames" }.lines(in: file, speaker: "Them")
        #expect(lines == [said(1.8, 3.2, "14 frames")])
    }

    @Test func aPauseThatStartsAtTheLongestPieceEndsCleanly() {
        var cutter = Utterances()
        // Someone talks for nearly 24 seconds, then trails off just before the cut.
        let levels = Array(repeating: Float(0.1), count: 234) + (1...10).map { 0.005 / Float($0) }
        var pieces = levels.compactMap { cutter.add($0) }
        if let last = cutter.end() { pieces.append(last) }
        #expect(pieces.count == 1)
        #expect(pieces.first?.range.lowerBound == 0)
        #expect(pieces.allSatisfy { !$0.range.isEmpty })
    }
}
