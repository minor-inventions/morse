import CloudBench
import Foundation
import MorseDictation
import MorseEval
import MorseSpeech

// `just speech-bench --cloud`: the shortlisted cloud speech providers and voices,
// measured with Savi's own keys before any of them ships.
//
//   just speech-bench --cloud [--speech openai,groq,…|none] [--voices fish,cartesia,…|none]
//                     [--runs 2] [--voice-runs 2] [--set …] [--limit N] [--no-keychain]
//                     [--no-parakeet] [--out <folder>]
//
// It finds each provider's key (environment variable, else the Keychain item under
// fyi.savi.morse.bench), skips providers without one, shows what the run would cost and asks
// y/n before anything is sent. Speech to text: the eval clips, scored exactly as the local
// models are (Scoring.swift), with Parakeet run alongside as the bar to beat. Voices: six
// assistant-style answers, time to first audio and in all, each answer transcribed back by
// Parakeet, and the audio saved for a blind listen. Keys are never printed or written.

struct VoiceResult: Codable {
    var voice: String
    var what: String
    var baseline: Bool
    var sentence: String
    /// One per run, request → first audio and → last byte.
    var firstAudioMs: [Double]
    var totalMs: [Double]
    var audioSeconds: Double?
    /// What Parakeet heard in the first run's audio, and how many words it got wrong.
    var heard: String?
    var wordErrors: Int?
    var words: Int
    var file: String?
    var failures: Int
    var notes: [String]?
}

struct CloudResults: Codable {
    var date: String
    var speechRuns: Int
    var voiceRuns: Int
    var estimatedCost: Double
    var speech: [Measurement]
    var voices: [VoiceResult]
    /// Letter → voice, for after the blind listen.
    var listenKey: [String: String]
}

func cloud(_ arguments: [String]) async throws {
    try Catalog.validateRehearsal()
    var rest = arguments[...]
    var speechIds = Catalog.speech.map(\.id)
    var voiceIds = Catalog.voices.map(\.id)
    var runs = 2
    var voiceRuns = 2
    var setPaths: [String] = []
    var limit = Int.max
    var useKeychain = true
    var withParakeet = true
    var outPath: String?
    func list(_ value: String?) -> [String] {
        let items = (value ?? "").split(separator: ",").map(String.init)
        return items == ["none"] ? [] : items
    }
    while let argument = rest.popFirst() {
        switch argument {
        case "--cloud": continue
        case "--speech": speechIds = list(rest.popFirst())
        case "--voices": voiceIds = list(rest.popFirst())
        case "--runs": runs = Int(rest.popFirst() ?? "") ?? runs
        case "--voice-runs": voiceRuns = Int(rest.popFirst() ?? "") ?? voiceRuns
        case "--set": setPaths.append(rest.popFirst() ?? "")
        case "--limit": limit = Int(rest.popFirst() ?? "") ?? limit
        case "--no-keychain": useKeychain = false
        case "--no-parakeet": withParakeet = false
        case "--out": outPath = rest.popFirst()
        default: throw Failure(description: "Unknown option \(argument) for --cloud")
        }
    }
    for id in speechIds where !Catalog.speech.contains(where: { $0.id == id }) {
        throw Failure(description: "Unknown speech provider \(id). Known: \(Catalog.speech.map(\.id).joined(separator: ", "))")
    }
    for id in voiceIds where !Catalog.voices.contains(where: { $0.id == id }) {
        throw Failure(description: "Unknown voice \(id). Known: \(Catalog.voices.map(\.id).joined(separator: ", "))")
    }
    if setPaths.isEmpty { setPaths = ["evals/synthetic.json", "evals/holdout.json", "evals/prose.json"] }
    let clips = speechIds.isEmpty ? [] : try loadClips(setPaths, limit: limit)

    // Keys: looked up once, kept in memory only, registered for scrubbing as they're read.
    let keys = Keys(keychain: useKeychain ? Keys.securityTool : nil)
    let accounts =
        Catalog.speech.filter { speechIds.contains($0.id) }.map(\.account)
        + Catalog.voices.filter { voiceIds.contains($0.id) }.map(\.account)
    var found: [String: String] = [:]
    for account in accounts where found[account.id] == nil {
        if let key = keys.key(account: account.id, env: account.env) { found[account.id] = key }
    }
    let plan = Plan(
        speech: speechIds, voices: voiceIds, clipSeconds: clips.map(\.seconds), speechRuns: runs, voiceRuns: voiceRuns,
        hasKey: { found[$0.id] != nil })
    print(
        "Cloud bench: \(clips.count) clips (\(String(format: "%.0f", clips.map(\.seconds).reduce(0, +))) s of audio) × \(runs) runs, "
            + "\(Catalog.sentences.count) answers × \(voiceRuns) runs.\n")
    print(plan.describe())
    guard !found.isEmpty else {
        print("\nNo keys found. Store each one in your own terminal (it asks for the key; nothing lands in your history):")
        var seen = Set<String>()
        for account in accounts where seen.insert(account.id).inserted {
            print("  \(account.name): \(Keys.storeCommand(account: account.id))    (keys: \(account.keysPage))")
        }
        print("or export the variable named above before running.")
        return
    }
    print("\nFor the least kept, before running:")
    var told = Set<String>()
    for account in accounts where found[account.id] != nil && told.insert(account.id).inserted {
        print("  \(account.name): \(account.privacy)")
    }
    print("\nRun it? [y/N] ", terminator: "")
    guard let answer = readLine()?.lowercased(), answer == "y" || answer == "yes" else {
        print("Nothing sent.")
        return
    }

    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd-HHmm"
    let stamp = formatter.string(from: Date())
    let out = evaluationURL(outPath ?? ".build/speech-bench/cloud/\(stamp)")
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

    let starter = WordList.starter
    let terms = keyterms(for: starter)
    let names = try namesAround()
    var measurements: [Measurement] = []

    // Speech to text. Parakeet first, on the same clips in the same run: the bar to beat.
    if withParakeet, !clips.isEmpty {
        print("\n— parakeet (local, the bar)")
        let engine = try await Parakeet.load(boosting: true, words: starter)
        _ = try await engine.run(samples: clips[0].samples, wav: clips[0].wav)
        measurements += try await measureSpeech("parakeet", clips: clips, runs: runs, starter: starter, names: names) {
            let run = try await engine.run(samples: $0.samples, wav: $0.wav)
            return HeardRun(text: run.text, finalMs: run.final)
        }
    }
    for entry in Catalog.speech where speechIds.contains(entry.id) {
        guard let key = found[entry.account.id] else { continue }
        print("\n— \(entry.id): \(entry.what)")
        let transcriber = try entry.make(key, terms)
        measurements += try await measureSpeech(entry.id, clips: clips, runs: runs, starter: starter, names: names) {
            try await transcriber.transcribe($0.samples)
        }
    }

    // Voices.
    var voices: [VoiceResult] = []
    var listenKey: [String: String] = [:]
    let voiceEntries = Catalog.voices.filter { voiceIds.contains($0.id) && found[$0.account.id] != nil }
    if !voiceEntries.isEmpty {
        print("\n— voices: loading Parakeet to hear them back…")
        let ears = try await Parakeet.load(boosting: false, words: .empty)
        let letters = Array("ABCDEFGHIJKLMNOP".map(String.init).prefix(voiceEntries.count)).shuffled()
        try FileManager.default.createDirectory(at: out.appending(path: "listen"), withIntermediateDirectories: true)
        for (entry, letter) in zip(voiceEntries, letters) {
            print("\n— \(entry.id): \(entry.what)\(entry.baseline ? " (baseline)" : "")")
            listenKey[letter] = entry.id
            voices += try await measureVoice(
                entry, voice: entry.make(found[entry.account.id]!), runs: voiceRuns, ears: ears, out: out, letter: letter)
        }
    }

    let results = CloudResults(
        date: stamp, speechRuns: runs, voiceRuns: voiceRuns, estimatedCost: plan.total, speech: measurements,
        voices: voices, listenKey: listenKey)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(results).write(to: out.appending(path: "results.json"))
    let table = summary(results)
    try table.write(to: out.appending(path: "summary.md"), atomically: true, encoding: .utf8)
    print("\n" + table)
    print("Every run: \(out.appending(path: "results.json").path)")
    if !voices.isEmpty {
        print("Blind listen: \(out.appending(path: "listen").path) (which letter is which: listenKey in results.json)")
    }
}

/// One provider over every clip. Stops early if the first three clips all fail (a bad key,
/// a retired model), rather than paying for the rest.
func measureSpeech(
    _ provider: String, clips: [Clip], runs: Int, starter: WordList, names: [String: WordList],
    transcribe: (Clip) async throws -> HeardRun
) async throws -> [Measurement] {
    var measurements: [Measurement] = []
    var failedClips = 0
    for (index, clip) in clips.enumerated() {
        var heard: [HeardRun] = []
        var failures = 0
        for run in 0..<runs {
            do {
                heard.append(try await transcribe(clip))
            } catch {
                failures += 1
                print("  \(clip.prompt.id) run \(run + 1): \(Redaction.scrub(String(describing: error)))")
            }
        }
        failedClips = heard.isEmpty ? failedClips + 1 : 0
        var measurement = try await score(
            heard.first?.text ?? "", provider: provider, clip: clip, starter: starter,
            names: names[String(clip.set.prefix { $0 != "-" })])
        measurement.finalMs = heard.map(\.finalMs)
        measurement.connectMs = heard.compactMap(\.connectMs)
        measurement.firstMs = heard.compactMap(\.firstMs)
        measurement.failures = failures
        let notes = Array(Set(heard.compactMap(\.note))).sorted()
        measurement.notes = notes.isEmpty ? nil : notes
        measurements.append(measurement)
        let missing = measurement.missingCodeWords
        print(
            "  \(clip.prompt.id): p50 \(format(percentile(measurement.finalMs, 0.5))) ms, "
                + "\(measurement.wordErrors)/\(measurement.words) words wrong"
                + (missing.isEmpty ? "" : ", missed \(missing.joined(separator: ", "))"))
        if failedClips == 3, index == 2 {
            print("  the first three clips all failed: skipping the rest of \(provider)")
            break
        }
    }
    return measurements
}

/// One voice over every answer, `runs` times. The first run's audio is saved twice: under
/// the voice's name, and under its letter for the blind listen.
func measureVoice(
    _ entry: VoiceEntry, voice: any Voice, runs: Int, ears: Parakeet, out: URL, letter: String
) async throws -> [VoiceResult] {
    var results = Catalog.sentences.map {
        VoiceResult(
            voice: entry.id, what: entry.what, baseline: entry.baseline, sentence: $0, firstAudioMs: [], totalMs: [],
            words: spokenWords($0).count, failures: 0)
    }
    var failures = 0
    for run in 0..<runs {
        for (index, sentence) in Catalog.sentences.enumerated() {
            let spoken: SpokenRun
            do {
                spoken = try await voice.speak(sentence)
            } catch {
                results[index].failures += 1
                failures += 1
                print("  answer \(index + 1) run \(run + 1): \(Redaction.scrub(String(describing: error)))")
                if run == 0, index == 2, failures == 3 {
                    print("  the first three answers all failed: skipping the rest of \(entry.id)")
                    return results
                }
                continue
            }
            results[index].firstAudioMs.append(spoken.firstAudioMs)
            results[index].totalMs.append(spoken.totalMs)
            if let note = spoken.note { results[index].notes = Array(Set((results[index].notes ?? []) + [note])) }
            guard run == 0 else { continue }
            let (samples, rate) = try Decode.samples(spoken.audio, format: spoken.format)
            results[index].audioSeconds = Double(samples.count) / Double(rate)
            let wav = WAV.encode(samples, rate: rate)
            let name = "\(entry.id)-\(index + 1).wav"
            try wav.write(to: out.appending(path: name))
            try wav.write(to: out.appending(path: "listen/\(letter)-\(index + 1).wav"))
            results[index].file = name
            let heard = try await ears.run(
                samples: Decode.resample(samples, from: rate, to: 16_000), wav: out.appending(path: name)
            ).text
            let errors = Score.wordErrors(heard: spokenWords(heard).joined(separator: " "), expected: spokenWords(sentence).joined(separator: " "))
            results[index].heard = heard
            results[index].wordErrors = errors.errors
            print(
                "  answer \(index + 1): first audio \(format(spoken.firstAudioMs)) ms, all \(format(spoken.totalMs)) ms, "
                    + "\(errors.errors)/\(errors.words) words heard wrong")
        }
    }
    return results
}

/// Lowercase words with numbers spelled out, so "42" and "forty two" match (as
/// research/speech-landscape/intelligibility.py scores the local voices).
func spokenWords(_ text: String) -> [String] {
    let ones = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen"
        .split(separator: " ").map(String.init)
    let tens = "_ _ twenty thirty forty fifty sixty seventy eighty ninety".split(separator: " ").map(String.init)
    func spell(_ number: Int) -> String {
        if number < 20 { return ones[number] }
        if number < 100 { return tens[number / 10] + (number % 10 == 0 ? "" : " " + ones[number % 10]) }
        return String(number)
    }
    var words: [String] = []
    let cleaned = text.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "-", with: " ")
    for token in cleaned.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }) {
        if let number = Int(token) { words += spell(number).split(separator: " ").map(String.init) } else { words.append(String(token)) }
    }
    return words
}

/// The short tables Savi pastes back.
func summary(_ results: CloudResults) -> String {
    var lines = ["## Speech to text: key release → final text, \(results.speechRuns) runs of each clip", ""]
    lines.append("| Provider | p50 ms | p90 ms | connect p50 | first words p50 | word accuracy | code-word prompts right | names around | fails | notes |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|---|")
    var providers: [String] = []
    for measurement in results.speech where !providers.contains(measurement.provider) { providers.append(measurement.provider) }
    for provider in providers {
        let mine = results.speech.filter { $0.provider == provider }
        let finals = mine.flatMap(\.finalMs)
        let errors = mine.map(\.wordErrors).reduce(0, +)
        let words = mine.map(\.words).reduce(0, +)
        let coded = mine.filter { $0.codeWords > 0 }
        let right = coded.filter { $0.missingCodeWords.isEmpty }.count
        let named = coded.compactMap(\.names)
        let namedRight = named.filter(\.missing.isEmpty).count
        let notes = Set(mine.flatMap { $0.notes ?? [] }).sorted().joined(separator: "; ")
        lines.append(
            "| \(provider) | \(format(percentile(finals, 0.5))) | \(format(percentile(finals, 0.9))) | "
                + "\(format(percentile(mine.flatMap(\.connectMs), 0.5))) | \(format(percentile(mine.flatMap(\.firstMs), 0.5))) | "
                + String(format: "%.1f%%", 100 * (1 - Double(errors) / Double(max(words, 1)))) + " | \(right)/\(coded.count) | "
                + (named.isEmpty ? "–" : "\(namedRight)/\(named.count)")
                + " | \(mine.map(\.failures).reduce(0, +)) | \(notes) |")
    }
    lines += ["", "## Voices: request → first audio, \(results.voiceRuns) runs of \(Catalog.sentences.count) answers", ""]
    lines.append("| Voice | first audio p50 | p90 | first request | whole answer p50 | words heard wrong | fails | notes |")
    lines.append("|---|---:|---:|---:|---:|---:|---:|---|")
    var voices: [String] = []
    for result in results.voices where !voices.contains(result.voice) { voices.append(result.voice) }
    for voice in voices {
        let mine = results.voices.filter { $0.voice == voice }
        let firsts = mine.flatMap(\.firstAudioMs)
        let cold = mine.first?.firstAudioMs.first
        let wrong = mine.compactMap(\.wordErrors).reduce(0, +)
        let words = mine.filter { $0.wordErrors != nil }.map(\.words).reduce(0, +)
        let notes = Set(mine.flatMap { $0.notes ?? [] }).sorted().joined(separator: "; ")
        lines.append(
            "| \(voice)\(mine.first?.baseline == true ? " (baseline)" : "") | \(format(percentile(firsts, 0.5))) | "
                + "\(format(percentile(firsts, 0.9))) | \(format(cold)) | \(format(percentile(mine.flatMap(\.totalMs), 0.5))) | "
                + "\(wrong)/\(words) | \(mine.map(\.failures).reduce(0, +)) | \(notes) |")
    }
    return lines.joined(separator: "\n") + "\n"
}
