import Foundation
import MorseCore
import MorseEval
import MorseSpeech
import MorseWake

// `turn-bench mine`: Savi's own recorded questions (`just record-evals`, part 2) through the
// same listening as `detect`, at many endings. His voice, his mic, his room: what `say`
// voices can't tell us (ADR 0035). The clips stay in Application Support; only numbers
// land in results/mine.json.
//
// Per ending: of the finished questions, how many ended on Smart Turn's word instead of
// the 2 s pause, and the wait from his last word to the end (p50, p90); how many questions
// were cut off before he finished (the ones with a thinking pause inside, and any other);
// and, with his real turns on this Mac (`just turn-times`), the whole wait that would give.

/// Where the recorded questions are: Application Support, or `TURN_MINE` (a folder).
let mineRecordings = environment["TURN_MINE"].map { Recordings(folder: URL(fileURLWithPath: $0)) } ?? .questions

/// `turn-bench fake-mine <folder>`: the question set said by a `say` voice over the room,
/// saved as `just record-evals` saves takes, to try `mine` before anyone has recorded
/// (`TURN_MINE=<folder> turn-bench mine`). Half a second of room before, 2.5 s after.
func fakeMine(into folder: URL, voice: String) throws {
    let set = try TestSet.load(here.appendingPathComponent("../../evals/questions-mine.json").standardizedFileURL)
    let recordings = Recordings(folder: folder)
    for prompt in set.prompts {
        let text = (prompt.say ?? prompt.expected).replacingOccurrences(of: "…", with: " [[slnc 1000]] ")
        let speech = try say(text, voice: voice)
        let take = overRoom(
            [Float](repeating: 0, count: rate / 2) + speech + [Float](repeating: 0, count: rate * 5 / 2),
            offset: Int(UInt64(stableName(voice), radix: 16)! % UInt64(rate)))
        try recordings.save(take, for: prompt, place: set.place)
    }
    print("\(set.prompts.count) questions in \(voice)'s voice saved to \(folder.path)")
}

/// One recorded question, ready to replay.
struct MineClip {
    var id: String
    /// Said with a thinking pause inside ("how do I… export this"): must not end there.
    var paused: Bool
    var samples: [Float]
    /// Where his last word ends, in seconds into `samples`.
    var speechEnd: Double
}

/// The recorded questions, each with a second of his own room before and three after
/// (from the clip's quiet tail, which `TakeEnd` keeps at 2.5 s or more), so every ending
/// fits inside the clip and the wake word has room to measure before the phrase.
func mineClips(_ recordings: Recordings = mineRecordings) throws -> [MineClip] {
    guard recordings.exists else { return [] }
    let set = try recordings.load()
    return try set.prompts.compactMap { prompt -> MineClip? in
        guard let url = set.clipURL(for: prompt, in: recordings.listURL) else { return nil }
        let take = try MorseEval.Clip.read(url)
        let tail = Array(take.suffix(rate))
        guard !tail.isEmpty else { return nil }
        let samples =
            (0..<rate).map { tail[$0 % tail.count] } + take + (0..<(3 * rate)).map { tail[$0 % tail.count] }
        // His last word: the end of the last stretch of speech at least 0.3 s long (100 ms
        // slices louder than 0.005 or three times the room before it, gaps of up to 0.3 s
        // joined). A click, breath or bump in the quiet tail is shorter. Softer than
        // `DictationEnd`'s 0.01: on his mic, soft syllables fall under that, and this is
        // the truth the listening is scored against, not the listening.
        let step = rate / 10
        let speaking = max(0.005, background(samples, before: rate) * 3)
        let starts = Array(stride(from: rate, to: rate + take.count - step, by: step))
        let loud = starts.filter { Audio.loudness(Array(samples[$0..<($0 + step)])) >= speaking }
        var runs: [(first: Int, last: Int, count: Int)] = []
        for start in loud {
            if let run = runs.last, start - run.last <= 3 * step {
                runs[runs.count - 1] = (run.first, start, run.count + 1)
            } else {
                runs.append((start, start, 1))
            }
        }
        let lastLoud = runs.last { $0.count >= 3 }?.last
        guard let lastLoud else {
            print("  skipped \(prompt.id): no speech found in it")
            return nil
        }
        return MineClip(
            id: prompt.id, paused: prompt.pauseAfter != nil, samples: samples,
            speechEnd: Double(lastLoud + step) / Double(rate))
    }
}

/// The time from the end of a turn to the first sound, in Savi's real turns: the part of
/// the wait that isn't the ending. `TURN_AFTER` (seconds) instead, if set. With neither,
/// 1.08 s: docs/research/assistant-latency.md's measured steps after the end (brain's first
/// words 1,168 ms less the smaller picture's 360, 180 ms to a piece to speak, Fish's 93).
func afterEnd() -> [Double] {
    if let fixed = Double(environment["TURN_AFTER"] ?? "") { return [fixed] }
    let real = TurnLog.standard.load().compactMap { turn -> Double? in
        guard let wait = turn.wait, let end = turn.stages[TurnTimeline.Stage.endDecided.rawValue] else { return nil }
        return Double(wait - end) / 1000
    }
    return real.isEmpty ? [defaultAfterEnd] : real
}

let defaultAfterEnd = 1.08

struct MineScore {
    var ending: Ending
    var finished = 0
    var heardFinished = 0
    var finishedCut = 0
    var paused = 0
    var pausedCut = 0
    /// Last word → end, for finished questions that weren't cut off.
    var delays: [Double] = []
    /// `delays` plus each real turn's time after the end: every pair.
    var waits: [Double] = []
    /// The same with the early start on (ADR 0035): the question goes out when the model
    /// first says "finished" in the last pause, so the rest of the wait runs from there,
    /// and the answer plays no sooner than the end.
    var earlyWaits: [Double] = []
}

func mine(endings: [Ending]) async throws -> [MineScore] {
    let clips = try mineClips()
    guard !clips.isEmpty else {
        print("No recorded questions yet in \(mineRecordings.folder.path). Run `just record-evals` first.")
        return []
    }
    let detector = try LiveKitDetector(.bundled)
    let judge = Judge(try SmartTurn(), speech: try await ParakeetSpeech.load(.standard))
    var endings = endings
    if let dump = environment["TURN_DUMP"] {
        // Every window the model would be asked about, for another model to score
        // (score_windows.py). An ending that never finishes visits every pause.
        let folder = URL(fileURLWithPath: dump)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        judge.onJudge = { key, samples in
            try MorseEval.Clip.write(samples, to: folder.appendingPathComponent("\(key).wav"))
        }
        endings = [Float(0.01), 0.006, 0.004].map {
            Ending(threshold: 1.01, finishedPause: DictationEnd.quickPause, floor: $0)
        }
    }
    if let file = environment["TURN_SCORES"] {
        let model = environment["TURN_MODEL"] ?? "sava"
        let all = try JSONDecoder().decode(
            [String: [String: Float]].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
        guard let table = all[model] else { fatalError("No \(model) in \(file): \(all.keys.sorted())") }
        judge.table = table
        judge.tableSeconds = (Double(environment["TURN_SCORE_MS"] ?? "") ?? 40) / 1000
        print("Scores from \(model) (\(table.count) windows), \(Int(judge.tableSeconds * 1000)) ms an answer")
    }
    var wakes: [String: Int] = [:]
    var missed: [String] = []
    var soft: [String] = []
    for clip in clips {
        // The app's threshold first; a lower one so a soft "Hey Jarvis" still gets scored
        // (listed, since the app wouldn't have woken on it).
        if let found = try detector.wakes(in: clip.samples, threshold: WakeModel.bundled.threshold, step: rate / 10)
            .first
        {
            wakes[clip.id] = found
        } else if let found = try detector.wakes(in: clip.samples, threshold: 0.2, step: rate / 10).first {
            wakes[clip.id] = found
            soft.append(clip.id)
        } else {
            missed.append(clip.id)
        }
    }
    let after = afterEnd()
    print(
        "clips: \(clips.count) (\(clips.filter(\.paused).count) with a thinking pause); wake word missed in \(missed.count)"
            + (missed.isEmpty ? "" : ": \(missed.joined(separator: ", "))"))
    if !soft.isEmpty {
        print("Woken only below the app's threshold (scored anyway): \(soft.joined(separator: ", "))")
    }
    print(
        environment["TURN_AFTER"] != nil
            ? "Time after the end: TURN_AFTER, \(Int(after[0] * 1000)) ms"
            : after == [defaultAfterEnd]
                ? "Time after the end: no real turns on this Mac yet, so the measured steps' \(Int(defaultAfterEnd * 1000)) ms"
                : "Time after the end, from \(after.count) real turns: median \(Int(median(after) * 1000)) ms")
    print(mineHeader(after: !after.isEmpty))
    var scores: [MineScore] = []
    for ending in endings {
        var score = MineScore(ending: ending)
        for clip in clips {
            guard let wake = wakes[clip.id] else { continue }
            let heard = try await listen(clip.samples, wake: wake, key: "m\(clip.id)", ending: ending, judge: judge)
            let cut = try await cutOff(clip, wake: wake, end: heard.end, judge: judge)
            if clip.paused {
                score.paused += 1
                if cut { score.pausedCut += 1 }
            } else {
                score.finished += 1
                if cut {
                    score.finishedCut += 1
                } else {
                    if heard.ending == .heardFinished { score.heardFinished += 1 }
                    let delay = heard.end - heard.lastSpeech
                    score.delays.append(delay)
                    let sent = (heard.judgedFinished ?? heard.end) - heard.lastSpeech
                    score.earlyWaits += after.map { max(delay, sent + $0) }
                }
            }
            if cut, environment["TURN_DEBUG"] != nil { print("  cut: \(clip.id) at \(heard.end)") }
        }
        score.waits = score.delays.flatMap { delay in after.map { delay + $0 } }
        scores.append(score)
        print(mineRow(score, after: !after.isEmpty))
    }
    return scores
}

/// Whether the turn ended before he'd finished: it ended before his last sound, and the
/// take's last word, as Parakeet hears the whole take, isn't among the last three it hears
/// in the turn. Both go through the same model, so its mishearing of his accent mostly
/// cancels out (how it hears "Hey Jarvis" varies, so only the end is compared); a breath
/// or a soft trailing sound that carries no word doesn't count.
func cutOff(_ clip: MineClip, wake: Int, end: Double, judge: Judge) async throws -> Bool {
    guard end < clip.speechEnd - 0.05 else { return false }
    let start = max(0, wake - Int(1.5 * Double(rate)))
    let endIndex = min(clip.samples.count, Int(end * Double(rate)))
    let pad = [Float](repeating: 0, count: rate / 2)
    let turn = try await judge.transcript(Array(clip.samples[start..<endIndex]) + pad, key: "turn\(clip.id)@\(endIndex)")
    let whole = try await judge.transcript(Array(clip.samples[start...]), key: "whole\(clip.id)")
    guard let last = words(whole).last else { return false }
    let cut = !words(turn).suffix(3).contains(last)
    if cut, environment["TURN_DEBUG"] != nil { print("  heard \"\(turn)\" of \"\(whole)\"") }
    return cut
}

func mineRow(_ s: MineScore, after: Bool) -> String {
    func ms(_ x: Double) -> String { x.isNaN ? "-" : "\(Int((x * 1000).rounded()))" }
    var row =
        "| \(s.ending) | \(s.heardFinished)/\(s.finished) | \(ms(median(s.delays))) | \(ms(percentile(s.delays, 0.9))) | \(s.pausedCut)/\(s.paused) | \(s.finishedCut)/\(s.finished) |"
    if after {
        row +=
            " \(ms(median(s.waits))) | \(ms(percentile(s.waits, 0.9))) | \(ms(median(s.earlyWaits))) | \(ms(percentile(s.earlyWaits, 0.9))) |"
    }
    return row
}

func mineHeader(after: Bool) -> String {
    var header =
        "| Ending | Finished questions ended early | Last word → end, median ms | p90 ms | Thinking pause cut off | Finished question cut off |"
    var rule = "|---|---|---|---|---|---|"
    if after {
        header += " Whole wait (estimate), median ms | p90 ms | With the early start, median ms | p90 ms |"
        rule += "---|---|---|---|"
    }
    return header + "\n" + rule
}

/// Every ending the sweep tries: today's, then Smart Turn at each threshold and pause,
/// with and without the open-end words. `TURN_ONLY` narrows it as in `detect`.
func mineEndings() -> [Ending] {
    if let only = environment["TURN_ONLY"] { return [.today] + parseEndings(only) }
    var endings: [Ending] = []
    for floor: Float in [0.01, 0.006, 0.004] {
        endings.append(Ending(threshold: nil, floor: floor))
        for guarded in [true, false] {
            for threshold: Float in [0.3, 0.5, 0.7, 0.8, 0.9] {
                for pause in [0.3, 0.4, 0.6, 0.8] {
                    endings.append(Ending(threshold: threshold, finishedPause: pause, guarded: guarded, floor: floor))
                }
            }
        }
    }
    return endings
}

/// "0.7g0.6,0.5@0.6f0.006": threshold, g for open-end words (or @ without), end pause, and
/// optionally f and the quietest slice that counts as talking.
func parseEndings(_ spec: String) -> [Ending] {
    spec.split(separator: ",").map { one in
        let parts = one.split(whereSeparator: { $0 == "g" || $0 == "@" || $0 == "f" })
        return Ending(
            threshold: Float(parts[0])!, finishedPause: Double(parts[1])!, guarded: one.contains("g"),
            floor: parts.count > 2 ? Float(parts[2])! : DictationEnd.speakingFloor)
    }
}
