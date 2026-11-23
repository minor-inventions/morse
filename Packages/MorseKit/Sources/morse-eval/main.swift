import Foundation
import MorseCore
import MorseEval
import MorsePipeline
import MorseSpeech

// `just eval`: runs a test set through the same pipeline the app uses and prints
// how many prompts got every code word right, word accuracy, and speed.
//
//   morse-eval --set evals/synthetic.json [--all] [--mine]
//
// --set   the test set (JSON). Later flags win, so `just eval --set other.json` works.
// --mine  your own recordings from `just record-evals` instead (Application Support).
// --all   print every prompt, not just the misses.

struct Failure: Error, CustomStringConvertible {
    let description: String
}

/// Has macOS `say` speak the prompt into a 16 kHz mono WAV.
func speak(_ text: String, voice: String, to url: URL) throws {
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = ["-v", voice, "--data-format=LEF32@16000", "-o", url.path, text]
    try say.run()
    say.waitUntilExit()
    guard say.terminationStatus == 0 else { throw Failure(description: "say failed for voice \(voice)") }
}

func clip(for prompt: Prompt, at index: Int, in set: TestSet, setURL: URL, scratch: URL) throws -> [Float] {
    if let recorded = set.clipURL(for: prompt, in: setURL) { return try Clip.read(recorded) }
    guard let text = prompt.say else { throw Failure(description: "\(prompt.id) has neither say nor audio") }
    let wav = scratch.appendingPathComponent("\(prompt.id).wav")
    try speak(text, voice: set.voice(for: index), to: wav)
    return try Clip.read(wav)
}

func main() async throws {
    var arguments = CommandLine.arguments.dropFirst()
    var setPath: String?
    var showAll = false
    while let argument = arguments.popFirst() {
        switch argument {
        case "--set": setPath = arguments.popFirst()
        case "--all": showAll = true
        case "--mine":
            let mine = Recordings.standard
            guard mine.exists else {
                throw Failure(description: "No recordings yet. Run `just record-evals` first.")
            }
            setPath = mine.listURL.path
        default: throw Failure(description: "Unknown option \(argument). Use --set <file.json>, --mine and --all.")
        }
    }
    guard let setPath else { throw Failure(description: "Pass a test set: --set evals/synthetic.json") }
    let setURL = URL(fileURLWithPath: setPath)
    let set = try TestSet.load(setURL)

    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("morse-eval/\(set.name)")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

    guard !set.prompts.isEmpty else { throw Failure(description: "\(setURL.path) has no prompts.") }
    let voices = set.voices.isEmpty ? "recorded" : "voices: \(set.voices.joined(separator: ", "))"
    print("Preparing \(set.prompts.count) clips (\(set.name), \(voices))…")
    let clips = try set.prompts.enumerated().map { index, prompt in
        try clip(for: prompt, at: index, in: set, setURL: setURL, scratch: scratch)
    }

    print("Loading the speech model…")
    let speech = try await ParakeetSpeech.load()
    let pipeline = Pipeline(speech: speech)
    print("Model: \(speech.name)\n")
    _ = try await pipeline.run(clips[0], context: Context(), mode: .dictate)  // warms up the Neural Engine

    var results: [ClipResult] = []
    for (prompt, samples) in zip(set.prompts, clips) {
        let dictation = try await pipeline.run(samples, context: Context(), mode: .dictate)
        let heard: String
        switch dictation.outcome {
        case .paste(let text): heard = text
        case .skip(let reason): heard = "(nothing: \(reason))"
        }
        let result = ClipResult(
            id: prompt.id, heard: heard,
            missing: Score.missingCodeWords(in: heard, codeWords: prompt.codeWords),
            errors: Score.wordErrors(heard: heard, expected: prompt.expected),
            milliseconds: dictation.took?.milliseconds)
        results.append(result)

        if showAll || !result.missing.isEmpty {
            let mark = result.missing.isEmpty ? "✓" : "✗"
            print("\(mark) \(prompt.id) (\(result.milliseconds.map { "\($0) ms" } ?? "never reached the model"))")
            print("    expected: \(prompt.expected)")
            print("    heard:    \(heard)")
            if !result.missing.isEmpty { print("    missed:   \(result.missing.joined(separator: ", "))") }
        }
    }

    print("\n" + Report(clips: results).summary)
}

do {
    try await main()
} catch {
    FileHandle.standardError.write(Data("morse-eval: \(error)\n".utf8))
    exit(1)
}
