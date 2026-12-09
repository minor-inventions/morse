// turn-bench: how long an assistant turn takes and how it ends, on prerecorded audio.
// No microphone, no permission prompts, no brain calls. See ../../README.md.
//
//   swift run -c release turn-bench detect        # end-of-turn rules: delay and cut-offs
//   swift run -c release turn-bench turns         # every stage, before and after each change
//   swift run -c release turn-bench transcripts   # the transcript made at the pause vs at the end
//   swift run -c release turn-bench connect [n]   # cold vs warm connection to api.openai.com, no key

import Foundation
import MorseWake

let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? "detect"
let voiceCount = Int(environment["TURN_VOICES"] ?? "") ?? voices.count
let chosenVoices = Array(voices.prefix(voiceCount))

switch command {
case "probe":
    // Smart Turn's score at every pause of a few clips, to see what it hears.
    let judge = Judge(try SmartTurn())
    let detector = try LiveKitDetector(.bundled)
    for clip in try finishedClips(voices: Array(voices.prefix(2))).prefix(6)
        + pausedClips(voices: Array(voices.prefix(2)), pauses: [1.4]).prefix(8)
    {
        guard let wake = try detector.wakes(in: clip.samples, threshold: 0.5, step: rate / 10).first else { continue }
        print(
            "\(clip.voice) \(clip.id) inner \(clip.innerPause ?? 0) rest at \(Double(clip.restStarts ?? 0) / Double(rate) - Double(wake) / Double(rate))"
        )
        _ = try await listen(
            clip.samples, wake: wake, key: clip.id + clip.voice, ending: Ending(threshold: 0.99, finishedPause: 0.5),
            judge: judge)
    }
case "detect-fixed":
    // A plain shorter pause for questions, no model (ADR 0024's proposed 1.0 s), for comparison.
    print(detectHeader)
    _ = try await detect(
        endings: [0.5, 1.0].map { Ending(threshold: 0, finishedPause: $0) }, voices: chosenVoices)
case "detect":
    var endings: [Ending] = [.today]
    for guarded in [false, true] {
        for threshold: Float in [0.5, 0.7, 0.9] {
            for pause in [0.4, 0.5, 0.6] {
                endings.append(Ending(threshold: threshold, finishedPause: pause, guarded: guarded))
            }
        }
    }
    if let only = environment["TURN_ONLY"] {
        // "0.7g0.6,0.5g0.6": threshold, g for open-end words, end pause.
        endings =
            [.today]
            + only.split(separator: ",").map { spec in
                let guarded = spec.contains("g")
                let parts = spec.split(whereSeparator: { $0 == "g" || $0 == "@" })
                return Ending(threshold: Float(parts[0])!, finishedPause: Double(parts[1])!, guarded: guarded)
            }
    }
    print(detectHeader)
    let scores = try await detect(endings: endings, voices: chosenVoices)
    try write(
        scores.map {
            [
                "ending": $0.ending.description, "finishedMedianMs": Int(median($0.finishedDelays) * 1000),
                "finishedP90Ms": Int(percentile($0.finishedDelays, 0.9) * 1000), "pausedCut": $0.pausedCut,
                "pausedTotal": $0.pausedTotal, "libriCut": $0.libriCut, "libriTotal": $0.libriTotal,
                "libriMedianMs": $0.libriDelays.isEmpty ? -1 : Int(median($0.libriDelays) * 1000),
                "missedWakes": $0.missedWakes,
            ] as [String: Any]
        }, to: "detect.json")
case "turns":
    try await turns(voices: Array(voices.prefix(Int(environment["TURN_VOICES"] ?? "") ?? 3)))
case "transcripts":
    try await transcripts(voices: chosenVoices)
case "connect":
    await connect(times: Int(arguments.dropFirst().first ?? "") ?? 8)
default:
    print("turn-bench detect | turns | transcripts | connect [n]")
}
