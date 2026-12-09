import Foundation
import MorseCore
import MorseSpeech
import MorseWake

// `turn-bench detect`: today's 2 s rule against Smart Turn at several settings, on
// finished questions (how soon it ends), questions with a pause inside (does it cut them
// off), and LibriSpeech's read sentences (real voices; does it cut them off).

struct Scored {
    var ending: Ending
    var finishedDelays: [Double] = []
    var pausedCut = 0
    var pausedTotal = 0
    var libriDelays: [Double] = []
    var libriCut = 0
    var libriTotal = 0
    var missedWakes = 0
    /// Speculative questions that would have been thrown away, and turns in all.
    var wasted = 0
    var turns = 0
}

/// LibriSpeech test-clean, read sentences by real people: the first `count` utterances.
func librispeech(count: Int) -> [(id: String, samples: [Float])] {
    let roots = [
        environment["MORSE_LIBRISPEECH"],
        NSHomeDirectory()
            + "/morse/.claude/worktrees/wake-word-0c2322/research/wake-word/.data/librispeech/LibriSpeech/test-clean",
    ].compactMap { $0 }
    guard let root = roots.first(where: { FileManager.default.fileExists(atPath: $0) }) else { return [] }
    let files = (FileManager.default.enumerator(atPath: root)?.allObjects as? [String] ?? [])
        .filter { $0.hasSuffix(".flac") }.sorted()
    // Every n-th file, so many speakers are in it.
    let stride = max(1, files.count / count)
    return files.enumerated().filter { $0.offset % stride == 0 }.prefix(count).compactMap { _, path in
        (try? load(URL(fileURLWithPath: root + "/" + path))).map { (path, $0) }
    }
}

func detect(endings: [Ending], voices: [String]) async throws -> [Scored] {
    let detector = try LiveKitDetector(.bundled)
    let judge = Judge(try SmartTurn(), speech: try await ParakeetSpeech.load(.standard))
    let finished = try finishedClips(voices: voices)
    let paused = try pausedClips(voices: voices)
    let libri = librispeech(count: Int(environment["TURN_LIBRI"] ?? "300") ?? 300)
    print("clips: \(finished.count) finished, \(paused.count) paused, \(libri.count) LibriSpeech")
    var wakes: [String: Int] = [:]
    for clip in finished + paused {
        let found = try detector.wakes(in: clip.samples, threshold: WakeModel.bundled.threshold, step: rate / 10).first
        wakes[clip.voice + clip.id + "\(clip.innerPause ?? 0)"] = found
    }
    var scores: [Scored] = []
    for ending in endings {
        var score = Scored(ending: ending)
        for clip in finished {
            guard let wake = wakes[clip.voice + clip.id + "0.0"] else {
                score.missedWakes += 1
                continue
            }
            let heard = try await listen(
                clip.samples, wake: wake, key: "f\(clip.voice)\(clip.id)", ending: ending, judge: judge)
            score.finishedDelays.append(heard.end - heard.lastSpeech)
            score.wasted += heard.wasted
            score.turns += 1
        }
        for clip in paused {
            guard let wake = wakes[clip.voice + clip.id + "\(clip.innerPause!)"], let rest = clip.restStarts else {
                score.missedWakes += 1
                continue
            }
            let key = "p\(clip.voice)\(clip.id)\(clip.innerPause!)"
            let heard = try await listen(clip.samples, wake: wake, key: key, ending: ending, judge: judge)
            score.pausedTotal += 1
            score.wasted += heard.wasted
            score.turns += 1
            if heard.end * Double(rate) < Double(rest) {
                score.pausedCut += 1
                if environment["TURN_DEBUG"] != nil { print("  cut: \(clip.voice) \(clip.id) \(clip.innerPause!)") }
            }
        }
        for (id, utterance) in libri {
            // A second of room before, as if the phrase had just been said; three after.
            let samples = overRoom(
                [Float](repeating: 0, count: rate) + utterance + [Float](repeating: 0, count: 3 * rate))
            let speaking = max(Audio.quiet, background(samples, before: rate) * 2)
            let step = rate / 10
            let loud = stride(from: rate, to: rate + utterance.count, by: step).filter {
                Audio.loudness(Array(samples[$0..<min(samples.count, $0 + step)])) >= speaking
            }
            guard let lastLoud = loud.last else { continue }
            let wake = rate - Int(0.3 * Double(rate))
            let heard = try await listen(samples, wake: wake, key: "l\(id)", ending: ending, judge: judge)
            score.libriTotal += 1
            score.wasted += heard.wasted
            score.turns += 1
            let speechEnd = Double(lastLoud + step) / Double(rate)
            if heard.end < speechEnd {
                score.libriCut += 1
            } else {
                score.libriDelays.append(heard.end - heard.lastSpeech)
            }
        }
        scores.append(score)
        print(row(score))
    }
    print(
        "Smart Turn: \(judge.runs.count) runs, median \(Int(median(judge.runs) * 1000)) ms, p90 \(Int(percentile(judge.runs, 0.9) * 1000)) ms"
    )
    return scores
}

func row(_ s: Scored) -> String {
    func ms(_ x: Double) -> String { x.isNaN ? "-" : "\(Int((x * 1000).rounded()))" }
    let cut = "\(s.pausedCut)/\(s.pausedTotal)"
    let libri = "\(s.libriCut)/\(s.libriTotal)"
    let wasted = "\(s.wasted)/\(s.turns)"
    return
        "| \(s.ending) | \(wasted) | \(ms(median(s.finishedDelays))) | \(ms(percentile(s.finishedDelays, 0.9))) | \(cut) | \(libri) | \(ms(median(s.libriDelays))) |"
}

let detectHeader = """
    | Ending | Speculative questions thrown away | Finished question: end after last word, median ms | p90 ms | Paused question cut off | LibriSpeech sentence cut off | LibriSpeech end after last word, median ms |
    |---|---|---|---|---|---|---|
    """
