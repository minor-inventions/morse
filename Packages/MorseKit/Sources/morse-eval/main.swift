import Foundation
import MorseContext
import MorseCore
import MorseDictation
import MorseDo
import MorseEval
import MorseModels
import MorseShell
import MorseSpeech
import Synchronization

// `just eval`: runs a test set through the same pipeline the app uses and prints
// how many prompts got every code word right, word accuracy, and speed.
//
//   morse-eval --set evals/synthetic.json [--model <id>] [--all] [--place <place>] [--words <file>] [--project <folder>]
//              [--nearby <file>] [--no-words] [--no-boost] [--no-code-words] [--no-near-misses] [--mine] [--json <file>] [--cleanup | --local-cleanup apple|qwen|qwen3.5-2b|gemma4-e4b|gemma4-e2b]
//
// --set       the test set (JSON). Later flags win, so `just eval --set other.json` works.
// --model     the speech model, by its id in Settings: parakeet-clean (default),
//             parakeet-verbatim, parakeet-multilingual or cohere-nano. Downloads it the
//             way the app does if it isn't on the Mac yet.
// --all       print every prompt, not just the misses.
// --place     where the text goes, which decides the rules that run: terminal,
//             editor, chat or prose. Default: the set's own place, else terminal.
// --words     a word list to use on top of Morse's starter list (never your own
//             words.txt, so results don't depend on whose Mac it runs on).
// --project   words from a project folder's names, as when Claude Code works there
//             (`--project .` is the morse repo, which the prompts are about).
// --nearby    a text file standing in for the text around the cursor: its code names
//             are used as the app uses what's on screen in a code place.
// --no-words  no word list at all, not even the starter list.
// --no-boost  apply word lists as text replacements only, without the word checker.
// --no-code-words  skip the code-words stage, to see what it adds.
// --no-near-misses skip matching near misses of the project's and the screen's names.
// --mine      your own recordings from `just record-evals` instead (Application Support).
//             `--mine messy` scores your messy dictations instead.
// --json      also write the summary as JSON, for `just scoreboard`.
// --cleanup   score the selected model and the meaning guard. Cloud usage can cost money.
//             MORSE_CLEANUP_KEY overrides API keys only. Plans use their own credentials.
// --local-cleanup apple|qwen|qwen3.5-2b|gemma4-e4b|gemma4-e2b   use a local model without reading
//             Morse's settings. Gemma 4 E2B, Qwen3 and the candidates (docs/research/cleanup-models.md)
//             download at their pinned commits on first use.

struct Failure: Error, CustomStringConvertible {
    let description: String
}

func main() async throws {
    var arguments = CommandLine.arguments.dropFirst()
    var setPath: String?
    var showAll = false
    var starter = WordList.starter
    var words = WordList.empty
    var boosting = true
    var project: WordList?
    var nearby: WordList?
    var codeWords = true
    var nearMisses = true
    var place: Place?
    var jsonPath: String?
    var model = SpeechModel.standard
    var cleaning = false
    var localCleanup: LocalTextModel?
    var candidate: TextWeights?
    var apps: [String]?
    while let argument = arguments.popFirst() {
        switch argument {
        case "--set": setPath = arguments.popFirst().map { evaluationURL($0).path }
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
            let url = evaluationURL(path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw Failure(description: "No word file at \(url.path)")
            }
            words = words.adding(WordFile(url: url).load())
        case "--project":
            guard let path = arguments.popFirst() else { throw Failure(description: "--project needs a folder") }
            let url = evaluationURL(path)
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
        case "--nearby":
            guard let path = arguments.popFirst() else { throw Failure(description: "--nearby needs a file") }
            let url = evaluationURL(path)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                throw Failure(description: "Can't read \(url.path)")
            }
            let list = NearbyNames.words(in: text)
            print("Nearby text: \(NearbyNames.names(in: text).count) code names → \(list.entries.count) words")
            nearby = list
        case "--assistant":
            guard let path = arguments.popFirst() else {
                throw Failure(description: "--assistant needs a list of apps")
            }
            if path == "mac" {
                let started = ContinuousClock.now
                let names = await MacWorkspace().spokenAppNames()
                print("\(names.count) app names on this Mac in \(started.duration(to: .now).milliseconds) ms")
                apps = names
                continue
            }
            apps = try String(contentsOf: evaluationURL(path), encoding: .utf8)
                .split(whereSeparator: \.isNewline).map(String.init).filter { !$0.hasPrefix("#") }
        case "--no-code-words": codeWords = false
        case "--no-near-misses": nearMisses = false
        case "--no-words": (starter, words) = (.empty, .empty)
        case "--no-boost": boosting = false
        case "--json":
            guard let path = arguments.popFirst() else { throw Failure(description: "--json needs a file") }
            jsonPath = evaluationURL(path).path
        case "--cleanup": cleaning = true
        case "--local-cleanup":
            let weights = [TextWeights.standard, .qwen3] + TextWeights.candidates
            let id = arguments.popFirst()
            if id == "apple" {
                localCleanup = .apple
            } else if let picked = weights.first(where: { $0.id == id }) {
                candidate = picked
            } else {
                let ids = (["apple"] + weights.map(\.id)).joined(separator: ", ")
                throw Failure(description: "--local-cleanup needs one of: \(ids).")
            }
            cleaning = true
        case "--model":
            guard let id = arguments.popFirst(), let picked = SpeechModel(id: id) else {
                let ids = SpeechModel.all.map(\.id).joined(separator: ", ")
                throw Failure(description: "--model needs one of: \(ids)")
            }
            model = picked
        case "--mine":
            // `--mine messy`: the messy dictations from the same sitting. (The questions aren't
            // scored here.)
            var mine = Recordings.standard
            if arguments.first == "messy" {
                arguments.removeFirst()
                mine = .messy
            }
            guard mine.exists else {
                throw Failure(description: "No recordings yet. Run `just record-evals` first.")
            }
            setPath = mine.listURL.path
        default:
            throw Failure(
                description:
                    "Unknown option \(argument). Use --set <file.json>, --model <id>, --mine, --all, --place <place>, --words <file>, --project <folder>, --nearby <file>, --no-words, --no-boost, --no-code-words, --no-near-misses, --json <file>, --cleanup."
            )
        }
    }
    guard let setPath else { throw Failure(description: "Pass a test set: --set evals/synthetic.json") }
    let setURL = URL(fileURLWithPath: setPath)
    let set = try TestSet.load(setURL)

    if let apps {
        let speech = try await SpeechEngines.load(model, boosting: boosting)
        return try await assistantNames(
            set, at: setURL, speech: speech, words: AssistantWords(apps: apps, user: words), showAll: showAll)
    }

    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("morse-eval/\(set.name)")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

    guard !set.prompts.isEmpty else { throw Failure(description: "\(setURL.path) has no prompts.") }
    let voices = set.voices.isEmpty ? "recorded" : "voices: \(set.voices.joined(separator: ", "))"
    print("Preparing \(set.prompts.count) clips (\(set.name), \(voices))…")
    let clips = try set.prompts.enumerated().map { index, prompt in
        guard let wav = try set.prepareClip(at: index, in: setURL, scratch: scratch, reuse: false) else {
            throw Failure(description: "\(prompt.id) has neither say nor audio")
        }
        return try Clip.read(wav)
    }

    print("Loading the speech model…")
    let loadStarted = ContinuousClock.now
    let speech = try await SpeechEngines.load(model, boosting: boosting)
    let loadMilliseconds = loadStarted.duration(to: .now).milliseconds
    let cleanup = cleaning ? try await evaluationCleanup(local: localCleanup, candidate: candidate) : nil
    let pipeline = Pipeline(
        speech: speech, starter: starter, words: words, cleanup: cleanup?.engine,
        codeWords: codeWords ? CodeWords.standard : .none, nearMisses: nearMisses && codeWords)
    // Project and nearby words come in through the context, as in the app; the project's win.
    let runPlace = place ?? set.place.flatMap(Place.init(rawValue:)) ?? .terminal
    let context = Context(place: runPlace, words: (nearby ?? .empty).adding(project ?? .empty))
    let listed = pipeline.words(for: context)
    let checked =
        model.engine != .parakeet
        ? "no word checker"
        : boosting
            ? "word checker on, listening for \(ParakeetSpeech.boostTerms(for: listed).count)" : "word checker off"
    print(
        "Model: \(speech.name), loaded in \(loadMilliseconds) ms, \(listed.entries.count) listed words, \(checked), place: \(runPlace.rawValue)\n"
    )
    let warmup = ContinuousClock.now
    _ = try await pipeline.run(clips[0], context: context, mode: .dictate)  // warms up the Neural Engine
    print("First run, with the word checker set up for this list: \(warmup.duration(to: .now).milliseconds) ms\n")

    var results: [ClipResult] = []
    var gate: [GateResult] = []
    var cleaned: [CleanupResult] = []
    for (prompt, samples) in zip(set.prompts, clips) {
        let prepared = await pipeline.prepare(context)  // as the app does at key-down
        let dictation = try await pipeline.run(samples, prepared: prepared, mode: .dictate)
        let heard: String
        switch dictation.outcome {
        case .paste(let text): heard = text
        case .skip(let reason): heard = "(nothing: \(reason))"
        }
        let misses = prompt.codeWords.compactMap { Score.miss($0, in: heard) }
        let result = ClipResult(
            id: prompt.id, heard: heard,
            missing: Score.missingCodeWords(in: heard, codeWords: prompt.codeWords),
            errors: Score.wordErrors(heard: heard, expected: prompt.expected),
            milliseconds: dictation.took?.milliseconds,
            fired: Revision(heard, changes: dictation.changes).counts.filter { $0.key != TextRules.spelling },
            rulesMicroseconds: Int(dictation.rulesTook / .microseconds(1)),
            plain: Score.split(heard: heard, expected: prompt.expected, codeWords: prompt.codeWords).plain,
            writtenWrong: misses.filter { $0 == .writtenWrong }.count,
            misheard: misses.filter { $0 == .misheard }.count)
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

        if cleanup != nil {
            let (result, pasted) = try await clean(
                samples, heard: heard, prompt: prompt, pipeline: pipeline, prepared: prepared)
            cleaned.append(result)
            if showAll { print("    cleanup \(prompt.id): \(result.outcome.rawValue)") }
            if showAll, result.outcome == .cleaned { print("    pasted:   \(pasted)") }
            // A local model's reply the checks turned down: made-up prompts, printed here only.
            if showAll, let reply = refusedReply.withLock({ $0.take() }) { print("    refused:  \(reply)") }
        }

        if showAll || !result.missing.isEmpty {
            let mark = result.missing.isEmpty ? "✓" : "✗"
            print("\(mark) \(prompt.id) (\(result.milliseconds.map { "\($0) ms" } ?? "never reached the model"))")
            print("    expected: \(prompt.expected)")
            print("    heard:    \(heard)")
            if !result.missing.isEmpty {
                let kinds = result.missing.map { word in
                    "\(word) (\(Score.miss(word, in: heard) == .writtenWrong ? "written wrong" : "misheard"))"
                }
                print("    missed:   \(kinds.joined(separator: ", "))")
            }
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

    let report = Report(clips: results)
    print("\n" + report.summary)
    if !gate.isEmpty { print("\n" + GateResult.summary(gate)) }
    let cleanupSummary = cleanup.map { CleanupSummary(model: $0.name, results: cleaned) }
    if let cleanupSummary { print("\n" + cleanupSummary.text) }
    if let jsonPath {
        let missed = gate.isEmpty ? nil : gate.filter { $0.needsCleanup && $0.skipped && !$0.heardRight }.count
        try EvalSummary(
            set: set.name, model: speech.name, report: report, modelLoadMilliseconds: loadMilliseconds,
            gateMissed: missed, cleanup: cleanupSummary
        ).write(to: URL(fileURLWithPath: jsonPath))
    }
}

@MainActor
func evaluationCleanup(local: LocalTextModel?, candidate: TextWeights?) async throws -> (
    engine: any Cleanup, name: String
) {
    let store = ProcessInfo.processInfo.environment["MORSE_TEXT_STORE"].map { URL(fileURLWithPath: $0) }
    if let candidate {
        let text = DownloadedText(store: store ?? CohereSpeech.store, weights: candidate)
        if !text.isInstalled {
            print(String(format: "Downloading %@ (%.1f GB) at its pinned commit…", candidate.name, candidate.gigabytes))
            try await text.download { _ in }
        }
        let cleanup = await ModelProviders.preparedCandidateCleanup(
            name: candidate.name, engine: text, refused: noteRefused)
        return (cleanup, candidate.name)
    }
    // Plan renewals must reach the real Keychain. API-key overrides cannot fund a plan request.
    let providers = ModelProviders(localText: DownloadedText(store: store ?? CohereSpeech.store, replacing: .qwen3))
    if let local {
        do {
            return (try await providers.preparedLocalCleanup(local, refused: noteRefused), local.name)
        } catch CleanupError.localUnavailable {
            throw Failure(description: "\(local.name) is unavailable on this Mac.")
        }
    }
    guard let defaults = UserDefaults(suiteName: AppIdentity.current.bundleID) else {
        throw Failure(description: "Can't read Morse's settings.")
    }
    let settings = CleanupSettings(defaults: defaults, keys: EnvironmentKey(), providers: providers)
    guard let source = settings.source else {
        throw Failure(description: "--cleanup needs a cleanup model picked in Morse's Settings.")
    }
    let engine = settings.makeCleanup()
    if engine is Unavailable { throw Failure(description: "--cleanup: check \(source.name) in Morse’s Settings.") }
    await settings.prewarmLocal()
    return (engine, source == .onDevice ? engine.name : "\(source.name) \(settings.model)")
}

/// The last reply a local cleanup model wrote that the checks turned down.
let refusedReply = Mutex<String?>(nil)
let noteRefused: @Sendable (String) -> Void = { reply in refusedReply.withLock { $0 = reply } }

/// MORSE_CLEANUP_KEY if set, else the Keychain, read only.
struct EnvironmentKey: KeyStore {
    let keychain = Keychain()
    let override = ProcessInfo.processInfo.environment["MORSE_CLEANUP_KEY"].flatMap { $0.isEmpty ? nil : $0 }
    func key(for account: String) -> String? { override ?? keychain.key(for: account) }
    func contains(_ account: String) -> Bool { override != nil || keychain.contains(account) }
    func setKey(_ key: String?, for account: String) throws {}
}

/// The same clip again, cleaned up as in the app, scored against the prompt's expected text.
func clean(_ samples: [Float], heard: String, prompt: Prompt, pipeline: Pipeline, prepared: PreparedContext)
    async throws
    -> (result: CleanupResult, pasted: String)
{
    let dictation = try await pipeline.run(samples, prepared: prepared, mode: .clean)
    var pasted = heard
    if case .paste(let text) = dictation.outcome { pasted = text }
    let outcome: CleanupOutcome
    var milliseconds: Int?
    switch dictation.cleanup {
    case .cleaned(let took, _):
        outcome = .cleaned
        milliseconds = took.milliseconds
    case .notNeeded, nil: outcome = .skipped
    case .failed(.changedMeaning): outcome = .changedMeaning
    case .failed(.unusable): outcome = .unusable
    case .failed: outcome = .failed
    }
    let result = CleanupResult(
        id: prompt.id, outcome: outcome, before: Score.wordErrors(heard: heard, expected: prompt.expected),
        after: Score.wordErrors(heard: pasted, expected: prompt.expected), milliseconds: milliseconds)
    return (result, pasted)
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
