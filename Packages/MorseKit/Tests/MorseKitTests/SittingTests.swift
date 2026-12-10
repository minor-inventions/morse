import Foundation
import Testing

@testable import MorseCore
@testable import MorseEval

/// The repo's `evals/` folder, from this file's place in it.
private let evals = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("evals")

private func scratchFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("morse-sitting-\(UUID().uuidString)")
}

/// 100 ms slices: `loud` for speech, `room` for quiet.
private let loud: Float = 0.05
private let room: Float = 0.003

/// Feeds slices of `level` to `end` for `seconds`, from `from`; the time it stopped, if it did.
private func feed(_ end: inout TakeEnd, level: Float, seconds: Double, from: Double) -> Double? {
    var time = from
    while time < from + seconds - 1e-9 {
        time += 0.1
        if end.heard(loudness: level, at: time) { return time }
    }
    return nil
}

@Suite struct SittingTests {
    @Test("One sitting records the dictation prompts, the questions and the messy dictations, in that order")
    func threeParts() throws {
        let sitting = try Sitting.standard(evals: evals, recordings: Recordings(folder: scratchFolder()))
        #expect(sitting.parts.map(\.name) == ["synthetic", "questions", "messy"])
        #expect(sitting.parts[0].prompts.count == 30)
        #expect(sitting.parts[1].prompts.count == 40)
        #expect(sitting.parts[2].prompts.count == 10)
    }

    @Test("Questions stop by themselves after a quiet stretch, so the clip keeps the real pause after the last word")
    func questionsStopThemselves() throws {
        let sitting = try Sitting.standard(evals: evals, recordings: Recordings(folder: scratchFolder()))
        #expect(sitting.parts.map(\.stop) == [.key, .quiet, .key])
    }

    @Test("The dictation clips stay where `just eval --mine` reads them; the others get their own folders")
    func folders() throws {
        let root = Recordings(folder: scratchFolder())
        let sitting = try Sitting.standard(evals: evals, recordings: root)
        #expect(sitting.parts[0].recordings.folder.path == root.folder.path)
        #expect(sitting.parts[1].recordings.folder.path == root.folder.appendingPathComponent("questions").path)
        #expect(sitting.parts[2].recordings.folder.path == root.folder.appendingPathComponent("messy").path)
        #expect(Recordings.questions.folder.path.hasSuffix("/Application Support/Morse/Recordings/questions"))
    }

    @Test("Every prompt in the sitting has its own id, so `--redo <id>` finds one clip")
    func uniqueIDs() throws {
        let sitting = try Sitting.standard(evals: evals, recordings: Recordings(folder: scratchFolder()))
        let ids = sitting.parts.flatMap { $0.prompts.map(\.id) }
        #expect(Set(ids).count == ids.count)
        let found = try #require(sitting.find("ask-so-if-i"))
        #expect(found.part.name == "questions")
        #expect(sitting.find("nope") == nil)
    }

    @Test("The whole sitting is estimated under 15 minutes")
    func fitsInFifteenMinutes() throws {
        let sitting = try Sitting.standard(evals: evals, recordings: Recordings(folder: scratchFolder()))
        #expect(sitting.estimatedMinutes <= 15)
        #expect(sitting.estimatedMinutes >= 8)
    }

    @Test("Each question is woken by the phrase; the unfinished ones mark where the pause goes")
    func questionSet() throws {
        let set = try TestSet.load(evals.appendingPathComponent("questions-mine.json"))
        #expect(set.prompts.allSatisfy { $0.say?.hasPrefix("Hey Jarvis, ") == true })
        let unfinished = set.prompts.filter { $0.pauseAfter != nil }
        #expect(unfinished.count == 10)
        for prompt in unfinished {
            let pauseAfter = try #require(prompt.pauseAfter)
            #expect(prompt.say?.contains("\(pauseAfter)…") == true, "\(prompt.id)")
        }
    }

    @Test("The messy dictations all need cleanup, and are said in plain prose")
    func messySet() throws {
        let set = try TestSet.load(evals.appendingPathComponent("mine-messy.json"))
        #expect(set.prompts.count == 10)
        #expect(set.prompts.allSatisfy { $0.cleanup == "clean" })
        #expect(set.place == "prose")
    }

    @Test("A recorded prompt keeps its pause mark and cleanup label, and the list keeps the set's place")
    func savedFieldsSurvive() throws {
        let recordings = Recordings(folder: scratchFolder())
        defer { try? FileManager.default.removeItem(at: recordings.folder) }
        var prompt = Prompt(
            id: "ask-how-do-i", say: "Hey Jarvis, how do I… get this in?", audio: nil,
            expected: "How do I get this in?",
            codeWords: [])
        prompt.pauseAfter = "how do I"
        prompt.cleanup = "clean"
        let voice = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.1 }
        try recordings.save(voice, for: prompt, place: "prose")

        let set = try recordings.load()
        #expect(set.place == "prose")
        let saved = try #require(set.prompts.first)
        #expect(saved.pauseAfter == "how do I")
        #expect(saved.cleanup == "clean")
    }

    @Test("A take stops by itself 2.5 s after the last word, and a one-second thinking pause doesn't stop it")
    func takeEndsAfterQuiet() {
        var end = TakeEnd()
        #expect(feed(&end, level: room, seconds: 0.5, from: 0) == nil)
        #expect(feed(&end, level: loud, seconds: 1.0, from: 0.5) == nil)
        #expect(feed(&end, level: room, seconds: 1.2, from: 1.5) == nil)
        #expect(feed(&end, level: loud, seconds: 1.0, from: 2.7) == nil)
        let stopped = feed(&end, level: room, seconds: 4, from: 3.7)
        #expect(abs((stopped ?? 0) - 6.2) < 0.05)
        #expect(end.heardSpeech)
    }

    @Test("Nobody talking for 6 s stops the take, and a take never runs past 20 s")
    func takeEndsWithoutSpeech() {
        var silent = TakeEnd()
        let stopped = feed(&silent, level: room, seconds: 10, from: 0)
        #expect(abs((stopped ?? 0) - TakeEnd.nothingSaid) < 0.05)
        #expect(!silent.heardSpeech)

        // Talking on and on, with a breath every second.
        var talker = TakeEnd()
        var time = 0.0
        var capped: Double?
        while capped == nil, time < 30 {
            capped =
                feed(&talker, level: room, seconds: 0.1, from: time)
                ?? feed(&talker, level: loud, seconds: 0.9, from: time + 0.1)
            time += 1
        }
        #expect(abs((capped ?? 0) - TakeEnd.longest) < 0.05)
        #expect(talker.ranOut)
        #expect(!silent.ranOut)
    }

    @Test("In a noisy room, speech is judged against the room's own level")
    func noisyRoom() {
        var end = TakeEnd()
        // The first check often comes before any audio has arrived: an empty slice reads 0.
        let emptyEnded = end.heard(loudness: 0, at: 0.1)
        #expect(!emptyEnded)
        // A loud room (0.02, above `Audio.quiet`) for half a second, then quiet-ish talk above it.
        #expect(feed(&end, level: 0.02, seconds: 0.5, from: 0.1) == nil)
        #expect(feed(&end, level: 0.08, seconds: 0.9, from: 0.6) == nil)
        let stopped = feed(&end, level: 0.02, seconds: 4, from: 1.5)
        #expect(abs((stopped ?? 0) - 4.0) < 0.05)
    }
}
