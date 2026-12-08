import Foundation
import MorseContext
import MorseCore
import MorseEval
import MorsePipeline
import MorseSpeech

// `just eval`: runs a test set through the same pipeline the app uses and prints
// how many prompts got every code word right, word accuracy, and speed.
//
//   morse-eval --set evals/synthetic.json [--all] [--place <place>] [--words <file>] [--project <folder>]
//              [--no-words] [--no-boost] [--mine]
//
// --set       the test set (JSON). Later flags win, so `just eval --set other.json` works.
// --all       print every prompt, not just the misses.
// --place     where the text goes, which decides the rules that run: terminal,
//             editor, chat or prose. Default: the set's own place, else terminal.
// --words     a word list to use on top of Morse's starter list (never your own
//             words.txt, so results don't depend on whose Mac it runs on).
// --project   words from a project folder's names, as when Claude Code works there
//             (`--project .` is the morse repo, which the prompts are about).
// --no-words  no word list at all, not even the starter list.
// --no-boost  apply word lists as text replacements only, without the word checker.
// --mine      your own recordings from `just record-evals` instead (Application Support).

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
    var starter = WordList.starter
    var words = WordList.empty
    var boosting = true
    var project: WordList?
    var place: Place?
    while let argument = arguments.popFirst() {
        switch argument {
        case "--set": setPath = arguments.popFirst().map { resolve($0).path }
        case "--all": showAll = true
        case "--place":
            let name = arguments.popFirst() ?? ""
            guard let chosen = Place(rawValue: name) else {
                let names = Place.allCases.map(\.rawValue).joined(separator: ", ")
                throw Failure(description: "--place needs one of: \(names)")
            }
            place = chosen
        case "--words":
            guard let path = arguments.popFirst() else { throw Failure(description: "--words needs a file") }
            let url = resolve(path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw Failure(description: "No word file at \(url.path)")
            }
            words = words.adding(WordFile(url: url).load())
        case "--project":
            guard let path = arguments.popFirst() else { throw Failure(description: "--project needs a folder") }
            let url = resolve(path)
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else {
                throw Failure(description: "No folder at \(url.path)")
            }
            let started = ContinuousClock.now
            let root = ProjectScanner.projectRoot(containing: url)
            let names = ProjectScanner().scan(root)
            let list = names.words
            let took = started.duration(to: .now)
            print(
                "Project \(root.lastPathComponent): \(names.files.count) files, \(names.folders.count) folders, "
                    + "\(names.symbols.count) code names → \(list.entries.count) words in \(took.milliseconds) ms")
            project = list
        case "--no-words": (starter, words) = (.empty, .empty)
        case "--no-boost": boosting = false
        case "--mine":
            let mine = Recordings.standard
            guard mine.exists else {
                throw Failure(description: "No recordings yet. Run `just record-evals` first.")
            }
            setPath = mine.listURL.path
        default:
            throw Failure(
                description:
                    "Unknown option \(argument). Use --set <file.json>, --mine, --all, --place <place>, --words <file>, --project <folder>, --no-words, --no-boost."
            )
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
    let speech = try await ParakeetSpeech.load(boosting: boosting)
    let pipeline = Pipeline(speech: speech, starter: starter, words: words)
    // Project words come in through the context, as in the app.
    let runPlace = place ?? set.place.flatMap(Place.init(rawValue:)) ?? .terminal
    let context = Context(place: runPlace, words: project ?? .empty)
    let listed = pipeline.words(for: context)
    let checked =
        boosting ? "word checker on, listening for \(ParakeetSpeech.boostTerms(for: listed).count)" : "word checker off"
    print("Model: \(speech.name), \(listed.entries.count) listed words, \(checked), place: \(runPlace.rawValue)\n")
    let warmup = ContinuousClock.now
    _ = try await pipeline.run(clips[0], context: context, mode: .dictate)  // warms up the Neural Engine
    print("First run, with the word checker set up for this list: \(warmup.duration(to: .now).milliseconds) ms\n")

    var results: [ClipResult] = []
    var gate: [GateResult] = []
    for (prompt, samples) in zip(set.prompts, clips) {
        let dictation = try await pipeline.run(samples, context: context, mode: .dictate)
        let heard: String
        switch dictation.outcome {
        case .paste(let text): heard = text
        case .skip(let reason): heard = "(nothing: \(reason))"
        }
        let result = ClipResult(
            id: prompt.id, heard: heard,
            missing: Score.missingCodeWords(in: heard, codeWords: prompt.codeWords),
            errors: Score.wordErrors(heard: heard, expected: prompt.expected),
            milliseconds: dictation.took?.milliseconds,
            fired: Revision(heard, changes: dictation.changes).counts.filter { $0.key != TextRules.spelling },
            rulesMicroseconds: Int(dictation.rulesTook / .microseconds(1)))
        results.append(result)
        if let label = prompt.cleanup {
            let gateStarted = ContinuousClock.now
            let signals = CleanupGate.signals(in: heard)
            gate.append(
                GateResult(
                    id: prompt.id, needsCleanup: label == "clean", signals: signals,
                    heardRight: result.errors.errors == 0, milliseconds: result.milliseconds,
                    gateMicroseconds: Int(gateStarted.duration(to: .now) / .microseconds(1))))
        }

        if showAll || !result.missing.isEmpty {
            let mark = result.missing.isEmpty ? "✓" : "✗"
            print("\(mark) \(prompt.id) (\(result.milliseconds.map { "\($0) ms" } ?? "never reached the model"))")
            print("    expected: \(prompt.expected)")
            print("    heard:    \(heard)")
            if !result.missing.isEmpty { print("    missed:   \(result.missing.joined(separator: ", "))") }
            if let decision = gate.last, decision.id == prompt.id {
                let names = decision.signals.sorted().map(\.rawValue).joined(separator: ", ")
                print(
                    "    cleanup:  \(decision.signals.isEmpty ? "skip" : "send (\(names))"), labelled \(prompt.cleanup ?? "")"
                )
            }
            if !result.fired.isEmpty {
                print(
                    "    rules:    \(result.fired.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))"
                )
            }
        }
    }

    print("\n" + Report(clips: results).summary)
    if !gate.isEmpty { print("\n" + GateResult.summary(gate)) }
}

/// What the cleanup gate decided for one labelled prompt, on what the speech model heard.
struct GateResult {
    let id: String
    let needsCleanup: Bool
    let signals: Set<CleanupGate.Signal>
    /// The speech model's text already matched the expected text, word for word.
    let heardRight: Bool
    let milliseconds: Int?
    let gateMicroseconds: Int

    var skipped: Bool { signals.isEmpty }

    static func summary(_ results: [GateResult]) -> String {
        let messy = results.filter(\.needsCleanup)
        let clean = results.filter { !$0.needsCleanup }
        let wrong = messy.filter(\.skipped)
        // A messy prompt the speech model already heard clean (it dropped the
        // "um") is fine to skip; one it heard messy is a real miss.
        let missed = wrong.filter { !$0.heardRight }
        let skippedClean = clean.filter(\.skipped)
        let times = results.filter(\.skipped).compactMap(\.milliseconds).sorted()
        let gateMax = results.map(\.gateMicroseconds).max() ?? 0
        var lines = [
            "Cleanup gate: skipped \(skippedClean.count) of \(clean.count) clean prompts; "
                + "skipped \(wrong.count) of \(messy.count) messy ones (\(missed.count) still messy as heard)",
            "Skipped prompts: median \(times.isEmpty ? 0 : times[times.count / 2]) ms to text, "
                + "slowest \(times.last ?? 0) ms; the gate itself took at most \(gateMax) µs",
        ]
        if !wrong.isEmpty { lines.append("Messy but skipped: \(wrong.map(\.id).joined(separator: ", "))") }
        let sent = clean.filter { !$0.skipped }
        if !sent.isEmpty {
            lines.append(
                "Clean but sent: "
                    + sent.map { "\($0.id) (\($0.signals.sorted().map(\.rawValue).joined(separator: ", ")))" }
                    .joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }
}

do {
    try await main()
} catch {
    FileHandle.standardError.write(Data("morse-eval: \(error)\n".utf8))
    exit(1)
}
