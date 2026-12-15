import Foundation
import Testing

@testable import MorseCore
@testable import MorseWake

// Savi's own assistant turns, timed and kept on his Mac (ADR 0006, 0035): stage names,
// milliseconds and how the turn ended, never words. `just turn-times` sums up the last N.

@Suite struct TurnRecordTests {
    @Test("A turn's record is milliseconds after the last word, how it ended, and which brain and voice")
    func record() throws {
        let timeline = TurnTimeline()
        timeline.mark(.wake, at: 10)
        timeline.mark(.lastSpeech, at: 12)
        timeline.mark(.endDecided, at: 12.6)
        timeline.mark(.requestSent, at: 12.7)
        timeline.mark(.firstToken, at: 13.5)
        timeline.mark(.firstSentence, at: 13.8)
        timeline.mark(.firstAudio, at: 14.1)
        timeline.ended(by: .heardFinished)
        timeline.sentEarly()
        timeline.droppedEarly()
        timeline.droppedEarly()
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let record = timeline.record(brain: "gpt-6-luna", voice: "Fish Audio", at: when)
        #expect(record.wait == 2100)
        #expect(
            record.stages == [
                "wake": -2000, "last speech": 0, "end": 600, "sent": 700, "first token": 1500, "first sentence": 1800,
                "first audio": 2100,
            ])
        #expect(record.ending == .heardFinished)
        #expect(record.early == true)
        #expect(record.dropped == 2)
        #expect(record.brain == "gpt-6-luna")
        #expect(record.voice == "Fish Audio")
        #expect(record.date == when)
    }

    @Test("A turn the user ended with the key says so; with nothing marked, it's unknown")
    func endings() {
        let timeline = TurnTimeline()
        #expect(timeline.record(brain: "b", voice: "v").ending == nil)
        timeline.ended(by: .key)
        timeline.ended(by: .pause)  // the first one wins, like the marks
        #expect(timeline.record(brain: "b", voice: "v").ending == .key)
    }

    @Test("The line in the log names how the turn ended")
    func summaryNamesEnding() {
        let timeline = TurnTimeline()
        timeline.mark(.lastSpeech, at: 1)
        timeline.mark(.firstAudio, at: 2)
        timeline.ended(by: .pause)
        #expect(timeline.summary == "turn: wait 1000 ms, ended by 2 s pause | last speech 0, first audio 1000")
    }
}

@Suite struct DictationEndingTests {
    func feed(_ end: inout DictationEnd, loud: Bool, from: Double, to: Double) -> DictationEnd.Action? {
        for tenth in Int((from * 10).rounded()) + 1...Int((to * 10).rounded()) {
            if let action = end.heard(loudness: loud ? 0.1 : 0.001, at: Double(tenth) / 10), action != .peek {
                if case .judge = action { continue }
                return action
            }
        }
        return nil
    }

    @Test("A turn that ends on the 2 s pause says so")
    func pause() {
        var end = DictationEnd(started: 0, judging: true)
        _ = feed(&end, loud: true, from: 0, to: 2)
        #expect(end.ending == nil)
        #expect(feed(&end, loud: false, from: 2, to: 4.5) == .finish)
        #expect(end.ending == .pause)
    }

    @Test("A turn Smart Turn heard finished says so")
    func heardFinished() {
        var end = DictationEnd(started: 0, judging: true)
        _ = feed(&end, loud: true, from: 0, to: 2)
        var action: DictationEnd.Action?
        for tenth in 21...30 where action == nil {
            let time = Double(tenth) / 10
            if case .judge(let pause, _) = end.heard(loudness: 0.001, at: time) {
                action = end.judged(complete: true, pause: pause, at: time)
            } else if end.heard(loudness: 0.001, at: time) == .finish {
                action = .finish
            }
        }
        #expect(action == .finish)
        #expect(end.ending == .heardFinished)
    }
}

@Suite struct TurnLogTests {
    private let folder = TestFolder()
    private var url: URL { folder.url.appendingPathComponent("turns.jsonl") }

    func record(_ wait: Int, ending: TurnTimeline.Ending = .heardFinished) -> TurnRecord {
        TurnRecord(
            date: Date(timeIntervalSince1970: 1_800_000_000), wait: wait,
            stages: ["last speech": 0, "first audio": wait],
            ending: ending, early: false, dropped: 0, brain: "b", voice: "v")
    }

    @Test("Turns are kept in a file of their own, newest last, and read back")
    func roundTrip() throws {
        let log = TurnLog(url: url)
        try log.add(record(1000))
        try log.add(record(2000))
        #expect(log.load().map(\.wait) == [1000, 2000])
    }

    @Test("Only the newest turns are kept")
    func keepsNewest() throws {
        let log = TurnLog(url: url, keep: 3)
        for wait in [1, 2, 3, 4, 5] { try log.add(record(wait)) }
        #expect(log.load().map(\.wait) == [3, 4, 5])
    }

    @Test("The file is this user's only, and holds no words")
    func ownerOnly() throws {
        let log = TurnLog(url: url)
        let files = FileManager.default
        try log.add(record(1234))
        #expect(try files.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
        // A log copied back with broader permissions must be private on the next write.
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try log.add(record(5678))
        #expect(try files.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
        #expect(log.load().map(\.wait) == [1234, 5678])
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("1234"))
        #expect(!text.contains("\n\n"))
    }

    @Test("Turns that finish at the same moment are all kept")
    func concurrent() async throws {
        let log = TurnLog(url: url)
        await withTaskGroup(of: Void.self) { group in
            for wait in 1...40 { group.addTask { try? log.add(self.record(wait)) } }
        }
        #expect(log.load().map(\.wait).compactMap { $0 }.sorted() == Array(1...40))
    }

    @Test("Clearing history deletes the turns too")
    func clear() throws {
        let log = TurnLog(url: url)
        try log.add(record(1))
        try log.clear()
        try log.clear()  // nothing there: fine
        #expect(log.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: log.url.path))
    }

    @Test("A missing or damaged file reads as no turns; damaged lines are skipped")
    func damaged() throws {
        #expect(TurnLog(url: url).load().isEmpty)
        try TurnLog(url: url).add(record(5))
        let handle = try FileHandle(forWritingTo: url)
        handle.seekToEndOfFile()
        handle.write(Data("not json\n".utf8))
        try handle.close()
        try TurnLog(url: url).add(record(6))
        #expect(TurnLog(url: url).load().map(\.wait) == [5, 6])
    }
}

@Suite struct TurnTimesTests {
    func turn(
        end: Int, sent: Int, token: Int, sentence: Int, audio: Int, ending: TurnTimeline.Ending = .heardFinished,
        early: Bool = false, dropped: Int = 0
    ) -> TurnRecord {
        TurnRecord(
            date: .now, wait: audio,
            stages: [
                "last speech": 0, "end": end, "sent": sent, "first token": token, "first sentence": sentence,
                "first audio": audio,
            ], ending: ending, early: early, dropped: dropped, brain: "b", voice: "v")
    }

    @Test("Each step of the wait, median and slowest 10%, adds up from the last word to the first sound")
    func steps() throws {
        // Three turns: steps 600/100/800/300/300, 600/100/900/300/300, 2000/100/800/300/300.
        let turns = [
            turn(end: 600, sent: 700, token: 1500, sentence: 1800, audio: 2100),
            turn(end: 600, sent: 700, token: 1600, sentence: 1900, audio: 2200),
            turn(end: 2000, sent: 2100, token: 2900, sentence: 3200, audio: 3500, ending: .pause),
        ]
        let times = TurnTimes(turns)
        let step = { (name: String) in try #require(times.steps.first { $0.name == name }).spread }
        #expect(try step(TurnTimes.waitingForEnd).median == 600)
        #expect(try step(TurnTimes.waitingForEnd).p90 == 2000)
        #expect(try step(TurnTimes.brain).median == 800)
        #expect(try step(TurnTimes.brain).p90 == 900)
        #expect(try step(TurnTimes.voice).median == 300)
        #expect(times.wait.median == 2200)
        #expect(times.wait.p90 == 3500)
        #expect(times.wait.count == 3)
    }

    @Test("How turns ended: how many, and the median wait of each")
    func endings() {
        let turns = [
            turn(end: 600, sent: 700, token: 1500, sentence: 1800, audio: 2100),
            turn(end: 2000, sent: 2100, token: 2900, sentence: 3200, audio: 3500, ending: .pause),
            turn(end: 2000, sent: 2100, token: 2900, sentence: 3200, audio: 3700, ending: .pause),
        ]
        let endings = TurnTimes(turns).endings
        #expect(endings.map(\.ending) == [.heardFinished, .pause])
        #expect(endings.map(\.wait.count) == [1, 2])
        // Nearest rank, as `just eval` and the scoreboard count.
        #expect(endings.map(\.wait.median) == [2100, 3500])
    }

    @Test("A question sent early starts before the end: its step from the end is negative")
    func early() throws {
        let turns = [turn(end: 600, sent: 300, token: 1100, sentence: 1300, audio: 1500, early: true, dropped: 1)]
        let times = TurnTimes(turns)
        #expect(try #require(times.steps.first { $0.name == TurnTimes.sending }).spread.median == -300)
        #expect(times.early == 1)
        #expect(times.dropped == 1)
    }

    @Test("Turns with no answer don't count towards the wait")
    func unanswered() {
        var failed = turn(end: 600, sent: 700, token: 1500, sentence: 1800, audio: 2100)
        failed.wait = nil
        failed.stages["first audio"] = nil
        let times = TurnTimes([failed, turn(end: 600, sent: 700, token: 1500, sentence: 1800, audio: 2000)])
        #expect(times.wait.count == 1)
        #expect(times.unanswered == 1)
    }

    @Test("The table is plain text with every step and the wait")
    func table() {
        let text = TurnTimes([turn(end: 600, sent: 700, token: 1500, sentence: 1800, audio: 2100)]).table
        for line in [
            TurnTimes.waitingForEnd, TurnTimes.sending, TurnTimes.brain, TurnTimes.firstPiece, TurnTimes.voice,
            "Wait",
        ] {
            #expect(text.contains(line))
        }
        #expect(text.contains("2100"))
    }
}
