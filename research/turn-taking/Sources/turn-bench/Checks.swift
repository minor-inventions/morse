import Foundation
import MorseCore
import MorseModels
import MorsePipeline
import MorseSpeech

// `turn-bench transcripts`: is the transcript made 0.2 s into the final pause as good as
// the one made at the end? The eval sets' sentences, said by `say`, through Parakeet both
// ways, scored against what was meant.
//
// `turn-bench connect`: how much a cold connection adds before the first byte, against
// one already open. A HEAD to api.openai.com's root with no key: nothing of the user's.

func words(_ text: String) -> [String] {
    text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
}

func errors(_ got: [String], _ want: [String]) -> Int {
    var row = Array(0...want.count)
    for (i, g) in got.enumerated() {
        var next = [i + 1] + Array(repeating: 0, count: want.count)
        for (j, w) in want.enumerated() { next[j + 1] = min(row[j + 1] + 1, next[j] + 1, row[j] + (g == w ? 0 : 1)) }
        row = next
    }
    return row[want.count]
}

func transcripts(voices: [String]) async throws {
    let speech = try await ParakeetSpeech.load(.standard)
    let sets = ["synthetic", "holdout", "prose"]
    var same = 0
    var total = 0
    var wordsWanted = 0
    var errorsEnd = 0
    var errorsAhead = 0
    for name in sets {
        let url = here.appendingPathComponent("../../evals/\(name).json").standardizedFileURL
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let setVoices = (json["voices"] as? [String]) ?? voices
        for prompt in json["prompts"] as! [[String: Any]] {
            let said = prompt["say"] as! String
            let expected = prompt["expected"] as! String
            for voice in setVoices.prefix(3) {
                let speechOnly = try say(said, voice: voice)
                // As the app records it: room before, the sentence, then quiet until the end.
                let recording = overRoom(
                    [Float](repeating: 0, count: rate / 2) + speechOnly + [Float](repeating: 0, count: rate))
                let step = rate / 10
                let speaking = max(Audio.quiet, Audio.loudness(Array(recording.prefix(rate / 2))) * 2)
                let lastLoud =
                    Array(stride(from: 0, to: recording.count - step, by: step)).last {
                        Audio.loudness(Array(recording[$0..<($0 + step)])) >= speaking
                    } ?? recording.count - step
                // Ahead: the pause 0.2 s old (the slice in which it was judged). At the end:
                // the pause 0.5 s old, trimmed as `finish` trims it.
                // Zeros after it, as `Pipeline.transcribe(_:context:)` adds (TURN_PAD to try others).
                let pad = Int((Double(environment["TURN_PAD"] ?? "") ?? Pipeline.pausePadding) * Double(rate))
                let ahead =
                    Array(recording.prefix(min(recording.count, lastLoud + step + rate / 5)))
                    + [Float](repeating: 0, count: pad)
                let atEnd = Audio.trimmingQuietEnd(
                    Array(recording.prefix(min(recording.count, lastLoud + step + rate / 2))))
                let a = try await speech.transcribe(ahead)
                let e = try await speech.transcribe(atEnd)
                total += 1
                if a == e {
                    same += 1
                } else if environment["TURN_DEBUG"] != nil {
                    print("  end:   \(e)\n  pause: \(a)")
                }
                let want = words(expected)
                wordsWanted += want.count
                errorsAhead += errors(words(a), want)
                errorsEnd += errors(words(e), want)
            }
        }
    }
    let line =
        "transcripts: \(same)/\(total) identical; word errors at the end \(errorsEnd)/\(wordsWanted) (\(String(format: "%.2f", Double(errorsEnd) * 100 / Double(wordsWanted)))%), in the pause \(errorsAhead)/\(wordsWanted) (\(String(format: "%.2f", Double(errorsAhead) * 100 / Double(wordsWanted)))%)"
    print(line)
    try write(
        [
            "identical": same, "total": total, "words": wordsWanted, "errorsAtEnd": errorsEnd,
            "errorsInPause": errorsAhead,
        ],
        to: "transcripts.json")
}

func connect(times: Int) async {
    let url = URL(string: "https://api.openai.com/v1")!
    var cold: [Double] = []
    var warm: [Double] = []
    for _ in 0..<times {
        // A new session each time: nothing pooled, as after a minute or two idle.
        let session = URLSession(configuration: .ephemeral)
        if let first = await Warmup.connect(to: url, http: session) { cold.append(Double(first.milliseconds) / 1000) }
        if let second = await Warmup.connect(to: url, http: session) { warm.append(Double(second.milliseconds) / 1000) }
        session.invalidateAndCancel()
        try? await Task.sleep(for: .milliseconds(300))
    }
    let extra = median(cold) - median(warm)
    print(
        "connect: cold \(Int(median(cold) * 1000)) ms, warm \(Int(median(warm) * 1000)) ms (median of \(cold.count)); a cold connection adds \(Int(extra * 1000)) ms"
    )
    try? write(
        [
            "coldMs": Int(median(cold) * 1000), "warmMs": Int(median(warm) * 1000), "extraMs": Int(extra * 1000),
            "runs": cold.count,
        ],
        to: "connect.json")
}
