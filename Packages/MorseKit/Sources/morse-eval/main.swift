import AVFoundation
import Foundation
import MorseCore
import MorseEval
import MorsePipeline
import MorseSpeech

// `just eval`: runs a test set through the same pipeline the app uses and prints
// how many prompts got every code word right, word accuracy, and speed.
//
//   morse-eval --set evals/synthetic.json [--all] [--words <file>] [--no-words] [--no-boost]
//
// --set       the test set (JSON). Later flags win, so `just eval --set other.json` works.
// --all       print every prompt, not just the misses.
// --words     a word list to use on top of Morse's starter list (never your own
//             words.txt, so results don't depend on whose Mac it runs on).
// --no-words  no word list at all, not even the starter list.
// --no-boost  apply word lists as text replacements only, without the word checker.

struct Failure: Error, CustomStringConvertible {
    let description: String
}

func samples(from url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    guard format.sampleRate == Double(Audio.sampleRate), format.channelCount == 1 else {
        throw Failure(description: "\(url.lastPathComponent) must be 16 kHz mono, got \(format)")
    }
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
        throw Failure(description: "Couldn't read \(url.lastPathComponent)")
    }
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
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
    if let audio = prompt.audio {
        return try samples(from: URL(fileURLWithPath: audio, relativeTo: setURL.deletingLastPathComponent()))
    }
    guard let text = prompt.say else { throw Failure(description: "\(prompt.id) has neither say nor audio") }
    let wav = scratch.appendingPathComponent("\(prompt.id).wav")
    try speak(text, voice: set.voice(for: index), to: wav)
    return try samples(from: wav)
}

/// `just eval` runs from inside the package, so relative paths are read from
/// the folder `just` was started in (MORSE_CALLER_DIR), not the package.
func resolve(_ path: String) -> URL {
    if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
    let base = ProcessInfo.processInfo.environment["MORSE_CALLER_DIR"] ?? FileManager.default.currentDirectoryPath
    return URL(fileURLWithPath: base).appendingPathComponent(path).standardizedFileURL
}

func main() async throws {
    var arguments = CommandLine.arguments.dropFirst()
    var setPath: String?
    var showAll = false
    var words = WordList.starter
    var boosting = true
    while let argument = arguments.popFirst() {
        switch argument {
        case "--set": setPath = arguments.popFirst()
        case "--all": showAll = true
        case "--words":
            guard let path = arguments.popFirst() else { throw Failure(description: "--words needs a file") }
            let url = resolve(path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw Failure(description: "No word file at \(url.path)")
            }
            words = words.adding(WordFile(url: url).load())
        case "--no-words": words = .empty
        case "--no-boost": boosting = false
        default:
            throw Failure(
                description:
                    "Unknown option \(argument). Use --set <file.json>, --all, --words <file>, --no-words, --no-boost."
            )
        }
    }
    guard let setPath else { throw Failure(description: "Pass a test set: --set evals/synthetic.json") }
    let setURL = URL(fileURLWithPath: setPath)
    let set = try TestSet.load(setURL)

    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("morse-eval/\(set.name)")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

    print("Preparing \(set.prompts.count) clips (\(set.name), voices: \(set.voices.joined(separator: ", ")))…")
    let clips = try set.prompts.enumerated().map { index, prompt in
        try clip(for: prompt, at: index, in: set, setURL: setURL, scratch: scratch)
    }

    print("Loading the speech model…")
    let speech = try await ParakeetSpeech.load(boosting: boosting)
    let pipeline = Pipeline(speech: speech, words: words)
    print("Model: \(speech.name), \(words.entries.count) listed words, word checker \(boosting ? "on" : "off")\n")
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
