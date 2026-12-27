import Foundation
import MorseCore
import MorseEval
import MorseShell
import MorseSpeech

/// `--assistant`: speaks requests to the speech model as the assistant hears them, plainly and
/// then listening for app names and the user's words, and prints what that changed.
func assistantNames(_ set: TestSet, at url: URL, speech: any SpeechToText, words: AssistantWords, showAll: Bool)
    async throws
{
    struct Row {
        let group: String, voice: String, expected: String, names: [String]
        let before, after: String
        let took: (before: Int, after: Int)
        func right(_ text: String) -> Int { names.filter { Score.miss($0, in: text) != .misheard }.count }
        func errors(_ text: String) -> Int {
            Score.split(heard: text, expected: expected, codeWords: names).plain.errors
        }
    }
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("morse-eval/\(set.name)")
    var rows: [Row] = []
    await words.prepare(speech)
    for voice in set.voices.isEmpty ? ["recorded"] : set.voices {
        var one = set
        if !set.voices.isEmpty { one.voices = [voice] }
        for (index, prompt) in set.prompts.enumerated() {
            guard let wav = try one.prepareClip(at: index, in: url, scratch: scratch, reuse: true) else { continue }
            let samples = try Clip.read(wav)
            if rows.isEmpty { _ = try await words.transcribe(samples, with: speech) }
            let start = ContinuousClock.now
            let before = try await speech.transcribe(samples)
            let middle = ContinuousClock.now
            let after = try await words.transcribe(samples, with: speech)
            rows.append(
                Row(
                    group: set.voices.isEmpty
                        ? (prompt.codeWords.isEmpty ? "plain" : "names") : String(prompt.id.prefix { $0 != "-" }),
                    voice: voice,
                    expected: prompt.expected, names: prompt.codeWords, before: before, after: after,
                    took: (start.duration(to: middle).milliseconds, middle.duration(to: .now).milliseconds)))
        }
    }
    func median(_ all: [Int]) -> Int { all.sorted()[all.count / 2] }
    func p90(_ all: [Int]) -> Int { all.sorted()[all.count * 9 / 10] }
    for row in rows where showAll ? row.before != row.after || row.right(row.after) < row.names.count : false {
        print("\(row.group) \(row.voice): \(row.expected)\n    \(row.before)\n  → \(row.after)")
    }
    print("group      clips   names heard right          other words wrong   changed")
    for group in Array(Set(rows.map(\.group))).sorted() {
        let some = rows.filter { $0.group == group }
        let names = some.map(\.names.count).reduce(0, +)
        let (was, now) = (some.map { $0.right($0.before) }.reduce(0, +), some.map { $0.right($0.after) }.reduce(0, +))
        func percent(_ n: Int) -> String { names == 0 ? "–" : "\(Int((100 * Double(n) / Double(names)).rounded()))%" }
        print(
            "\(group.padding(toLength: 10, withPad: " ", startingAt: 0)) \(some.count)"
                + "     \(was) → \(now) of \(names) (\(percent(was)) → \(percent(now)))"
                + "     \(some.map { $0.errors($0.before) }.reduce(0, +)) → \(some.map { $0.errors($0.after) }.reduce(0, +))"
                + "     \(some.filter { $0.before != $0.after }.count)")
    }
    let (was, now) = (rows.map(\.took.before), rows.map(\.took.after))
    print("time       median \(median(was)) → \(median(now)) ms, p90 \(p90(was)) → \(p90(now)) ms")
}
