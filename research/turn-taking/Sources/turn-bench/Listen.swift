import Foundation
import MorseCore
import MorseSpeech
import MorseTurnTaking

// A hands-free question's listening, replayed on a clip: the app's own `DictationEnd`, fed a
// 100 ms slice at a time on the clip's clock, as `AppModel.watchEnding` feeds it. The
// end-of-turn model's answer arrives after the time it really took to run.

/// How the turn decides it's over.
struct Ending: Hashable, CustomStringConvertible {
    /// Nil: today's rule (a 2 s pause, or "done").
    var threshold: Float?
    var finishedPause = DictationEnd.quickPause
    /// Also require the transcript made in the pause not to stop on "and", "um", "to" (`OpenEnd`).
    var guarded = false
    /// The quietest slice that counts as talking (`DictationEnd.speakingFloor`).
    var floor = DictationEnd.speakingFloor

    static let today = Ending(threshold: nil)
    var description: String {
        guard let threshold else {
            return floor == DictationEnd.speakingFloor ? "2 s pause only" : "2 s pause only, talking from \(floor)"
        }
        if threshold == 0 { return "plain \(finishedPause) s pause, no model" }
        let soft = floor == DictationEnd.speakingFloor ? "" : ", talking from \(floor)"
        return "\(turnModelName) ≥ \(threshold)\(guarded ? " + open-end words" : ""), end at \(Int(finishedPause * 1000)) ms\(soft)"
    }
}

/// The end-of-turn model the bench asks: Smart Turn, or another's scores (`TURN_SCORES`).
let turnModelName =
    environment["TURN_SCORES"] == nil ? "Smart Turn" : (environment["TURN_MODEL"] ?? "sava") == "sava" ? "SAVA" : "Haku"

struct Listened {
    /// Seconds into the clip.
    var start: Double
    var lastSpeech: Double
    var end: Double
    var peek: Double?
    /// Start of the pause the end came in, for transcribing ahead: when it was 0.2 s old.
    var pauseJudged: Double?
    /// How many times the model was asked.
    var judged = 0
    /// When the model (and the words) first said "finished" in the pause the turn ended in:
    /// where a speculative question would go out.
    var judgedFinished: Double?
    /// Times it said "finished" and the user then talked on: each a speculative question
    /// that would have been thrown away.
    var wasted = 0
    /// What ended it, as the app logs it: Smart Turn, the 2 s pause, or nil if the clip ran out.
    var ending: TurnTimeline.Ending?
}

/// Runs the end-of-turn model, once per (clip, sample) pair, and keeps how long each run took.
final class Judge {
    let model: any TurnDetector
    let speech: (any SpeechToText)?
    private var memo: [String: (Float, Double)] = [:]
    private var texts: [String: String] = [:]
    private(set) var runs: [Double] = []
    /// Another model's scores, by the same keys, in place of `model` (`turn-bench mine` with
    /// `TURN_SCORES`), and how long that model is taken to need for an answer.
    var table: [String: Float]?
    var tableSeconds = 0.04
    /// Called with each window the model is asked about, by key (`TURN_DUMP`).
    var onJudge: ((String, [Float]) throws -> Void)?

    init(_ model: any TurnDetector, speech: (any SpeechToText)? = nil) {
        self.model = model
        self.speech = speech
    }

    /// What Parakeet hears in the turn so far, as the app transcribes it in the pause.
    func transcript(_ samples: [Float], key: String) async throws -> String {
        if let known = texts[key] { return known }
        let text = try await speech?.transcribe(samples) ?? ""
        texts[key] = text
        return text
    }

    func probability(_ samples: [Float], key: String) throws -> (Float, Double) {
        if let known = memo[key] { return known }
        try onJudge?(key, samples)
        if let table {
            guard let p = table[key] else { fatalError("No score for \(key) in TURN_SCORES: dump again.") }
            memo[key] = (p, tableSeconds)
            return (p, tableSeconds)
        }
        let started = ContinuousClock.now
        let p = try model.finished(samples)
        let seconds = Double(started.duration(to: .now).milliseconds) / 1000
        runs.append(seconds)
        memo[key] = (p, seconds)
        return (p, seconds)
    }
}

/// The room's level before `end`: the quieter quarter of the last 4 s of 100 ms chunks.
func background(_ samples: [Float], before end: Int) -> Float {
    let step = rate / 10
    let start = max(0, end - 40 * step)
    let levels = stride(from: start, to: end - step + 1, by: step).map {
        Audio.loudness(Array(samples[$0..<($0 + step)]))
    }
    let sorted = levels.sorted()
    return sorted.isEmpty ? 0 : sorted[sorted.count / 4]
}

/// Listens to `samples` from `start` (a sample index: the assistant's key tapped) the way the
/// app does, until the end. Unlike the app after a key, it measures the room before `start`,
/// so each ending's quietest-slice floor (`Ending.floor`) takes effect; the app keeps
/// `Audio.quiet` then.
func listen(_ samples: [Float], start: Int, key: String, ending: Ending, judge: Judge?) async throws -> Listened {
    let step = rate / 10
    let started = Double(start) / Double(rate)
    let recordingStart = start
    var end = DictationEnd(
        started: started, background: background(samples, before: start), judging: ending.threshold != nil,
        finishedPause: ending.finishedPause, floor: ending.floor)
    var result = Listened(start: started, lastSpeech: started, end: Double(samples.count) / Double(rate))
    var pending: (pause: Int, complete: Bool, at: Double)?
    var finishedAt: Double?
    var index = start + step
    while index <= samples.count {
        let time = Double(index) / Double(rate)
        if let answer = pending, answer.at <= time {
            pending = nil
            if answer.complete { finishedAt = answer.at }
            if end.judged(complete: answer.complete, pause: answer.pause, at: answer.at) == .finish {
                result.judgedFinished = finishedAt
                result.end = answer.at
                result.ending = end.ending
                break
            }
        }
        let before = end.pause
        let action = end.heard(loudness: Audio.loudness(Array(samples[(index - step)..<index])), at: time)
        if end.pause != before, finishedAt != nil {
            // Talking again after a "finished": that speculative question is thrown away.
            result.wasted += 1
            finishedAt = nil
        }
        switch action {
        case .finish:
            result.judgedFinished = finishedAt
            result.end = time
            result.lastSpeech = end.lastSpeech ?? started
            result.ending = end.ending
            return result
        case .peek:
            result.peek = result.peek ?? time
        case .judge(let pause, let seconds):
            guard let judge, let threshold = ending.threshold else { break }
            let from = max(recordingStart, index - Int(seconds * Double(rate)))
            var (p, took) = try judge.probability(Array(samples[from..<index]), key: "\(key)@\(index)")
            if ending.guarded {
                let text = try await judge.transcript(Array(samples[recordingStart..<index]), key: "\(key)@\(index)")
                if OpenEnd.open(text) { p = 0 }
                // The transcript runs beside the model; the slower of the two decides. ~100 ms.
                took = max(took, 0.1)
            }
            result.judged += 1
            if environment["TURN_DEBUG"] != nil {
                print(String(format: "  %@ t=%.1f p=%.3f", key, time - started, p))
            }
            result.pauseJudged = time
            pending = (pause, p >= threshold, time + took)
        case .check, nil:
            break
        }
        index += step
    }
    result.lastSpeech = end.lastSpeech ?? started
    return result
}
