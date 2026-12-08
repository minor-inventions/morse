import Foundation
import MorseContext
import MorseCore
import MorseEval
import MorsePipeline
import MorseSpeech
import Security

// speech-bench: the same clips through local Parakeet and Deepgram's streaming API.
//
//   just speech-bench [--runs 5] [--providers parakeet,nova-3,nova-3+keyterms,flux-turn,flux-close]
//                     [--set evals/synthetic.json --set evals/holdout.json ...] [--limit N] [--json out.json]
//
// For each clip and provider it measures end of audio → final text, `--runs` times,
// and prints p50 and p90. Accuracy is scored on the text Morse would paste: each
// provider's transcript goes through the same spelling and text rules as in the app
// (no cleanup), then against the set's expected text and code words, as `just eval` does.
//
// The Deepgram key comes from DEEPGRAM_API_KEY or the Keychain item
// fyi.savi.morse.bench / deepgram. It is never printed or written anywhere.
// Clips are spoken by macOS `say`, never a person's voice.

struct Failure: Error, CustomStringConvertible {
    let description: String
}

struct Clip {
    let set: String
    let wav: URL
    let prompt: Prompt
    let place: Place
    let samples: [Float]
    var seconds: Double { Double(samples.count) / Double(Audio.sampleRate) }
}

/// A finished transcript, handed to the pipeline so its text stages run unchanged.
struct Heard: SpeechToText {
    let name = "heard"
    let text: String
    func transcribe(_ samples: [Float]) async throws -> String { Transcript.clean(text) }
}

struct Measurement: Codable {
    var provider: String
    var clip: String
    var set: String
    var seconds: Double
    var connectMs: [Double]
    var finalMs: [Double]
    var eagerMs: [Double]
    var firstMs: [Double]
    var failures: Int
    var unflagged: Int
    var transcript: String
    var pasted: String
    var expected: String
    /// The model's own words against what `say` spoke, before Morse's spelling and rules.
    var rawWordErrors: Int
    var rawWords: Int
    var wordErrors: Int
    var words: Int
    var missingCodeWords: [String]
    var codeWords: Int
}

func resolve(_ path: String) -> URL {
    if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
    let base = ProcessInfo.processInfo.environment["MORSE_CALLER_DIR"] ?? FileManager.default.currentDirectoryPath
    return URL(fileURLWithPath: base).appendingPathComponent(path).standardizedFileURL
}

func speak(_ text: String, voice: String, to url: URL) throws {
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = ["-v", voice, "--data-format=LEF32@16000", "-o", url.path, text]
    try say.run()
    say.waitUntilExit()
    guard say.terminationStatus == 0 else { throw Failure(description: "say failed for voice \(voice)") }
}

func deepgramKey() -> String? {
    if let key = ProcessInfo.processInfo.environment["DEEPGRAM_API_KEY"], !key.isEmpty { return key }
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "fyi.savi.morse.bench",
        kSecAttrAccount as String: "deepgram",
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
}

func percentile(_ values: [Double], _ p: Double) -> Double? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let rank = p * Double(sorted.count - 1)
    let low = Int(rank.rounded(.down))
    let high = min(low + 1, sorted.count - 1)
    return sorted[low] + (sorted[high] - sorted[low]) * (rank - Double(low))
}

func ms(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
}

func format(_ value: Double?) -> String { value.map { String(format: "%.0f", $0) } ?? "–" }

/// Models that run on this Mac. `py:<name>` runs Tools/speech-bench/python/worker.py.
let local: Set<String> = ["parakeet", "parakeet-plain", "nemotron-lite", "whisper-turbo", "whisper-turbo-632mb"]

func main() async throws {
    var arguments = CommandLine.arguments.dropFirst()
    var setPaths: [String] = []
    var runs = 5
    var providers = ["parakeet", "nova-3", "nova-3+keyterms", "flux-turn", "flux-close"]
    var limit = Int.max
    var jsonPath: String?
    while let argument = arguments.popFirst() {
        switch argument {
        case "--set": setPaths.append(arguments.popFirst() ?? "")
        case "--runs": runs = Int(arguments.popFirst() ?? "") ?? runs
        case "--providers": providers = (arguments.popFirst() ?? "").split(separator: ",").map(String.init)
        case "--limit": limit = Int(arguments.popFirst() ?? "") ?? limit
        case "--json": jsonPath = arguments.popFirst()
        default: throw Failure(description: "Unknown option \(argument)")
        }
    }
    if setPaths.isEmpty { setPaths = ["evals/synthetic.json", "evals/holdout.json", "evals/prose.json"] }
    for provider in providers where !local.contains(provider) && !provider.hasPrefix("py:") && Deepgram.Model(rawValue: provider) == nil {
        throw Failure(description: "Unknown provider \(provider)")
    }

    // Clips, spoken by `say` the way `just eval` makes them.
    var clips: [Clip] = []
    for path in setPaths {
        let url = resolve(path)
        let set = try TestSet.load(url)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("speech-bench/\(set.name)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let place = set.place.flatMap(Place.init(rawValue:)) ?? .terminal
        for (index, prompt) in set.prompts.enumerated().prefix(limit) {
            guard let text = prompt.say else { continue }
            let wav = scratch.appendingPathComponent("\(prompt.id).wav")
            if !FileManager.default.fileExists(atPath: wav.path) {
                try speak(text, voice: set.voice(for: index), to: wav)
            }
            clips.append(Clip(set: set.name, wav: wav, prompt: prompt, place: place, samples: try MorseEval.Clip.read(wav)))
        }
    }
    let total = clips.map(\.seconds).reduce(0, +)
    print("\(clips.count) clips, \(String(format: "%.0f", total)) s of audio, \(runs) runs each\n")

    let starter = WordList.starter
    var key: String?
    if providers.contains(where: { Deepgram.Model(rawValue: $0) != nil }) {
        key = deepgramKey()
        guard key != nil else {
            throw Failure(
                description: """
                    No Deepgram key. In your own terminal, run:
                        security add-generic-password -U -s fyi.savi.morse.bench -a deepgram -w
                    and paste the key when it asks (or export DEEPGRAM_API_KEY).
                    """)
        }
    }

    var measurements: [Measurement] = []
    var peaks: [String: Double] = [:]
    for provider in providers {
        print("— \(provider)")
        var parakeet: ParakeetSpeech?
        var engine: (any LocalEngine)?
        switch provider {
        case "parakeet", "parakeet-plain":
            print("  loading Parakeet…")
            let speech = try await ParakeetSpeech.load(.standard, boosting: provider == "parakeet")
            await speech.prepare(words: starter)
            _ = try await speech.transcribe(clips[0].samples, words: starter)  // warms up the Neural Engine
            parakeet = speech
        case "nemotron-lite": engine = try await NemotronLite.load()
        case "whisper-turbo": engine = try await Whisper.load(model: "openai_whisper-large-v3-v20240930_turbo")
        case "whisper-turbo-632mb": engine = try await Whisper.load(model: "openai_whisper-large-v3-v20240930_turbo_632MB")
        default:
            if provider.hasPrefix("py:") {
                let name = String(provider.dropFirst(3))
                let worker = try PythonWorker(model: name, streaming: name.hasSuffix("-stream"))
                try await worker.waitUntilReady()
                engine = worker
            }
        }
        if let engine {
            _ = try await engine.run(samples: clips[0].samples, wav: clips[0].wav)  // warm-up
        }
        let model = Deepgram.Model(rawValue: provider)
        // Keyterms: the written form of the same words Parakeet's word checker listens for.
        let keyterms = Array(Set(ParakeetSpeech.boostTerms(for: starter).compactMap { said in
            starter.entries.last { $0.said == said }?.written
        })).sorted()

        for clip in clips {
            var finals: [Double] = []
            var connects: [Double] = []
            var eagers: [Double] = []
            var firsts: [Double] = []
            var failures = 0
            var unflagged = 0
            var transcript = ""
            for run in 0..<runs {
                do {
                    if let engine {
                        let result = try await engine.run(samples: clip.samples, wav: clip.wav)
                        finals.append(result.final)
                        if let first = result.first { firsts.append(first) }
                        if run == 0 { transcript = result.text }
                    } else if let parakeet {
                        let started = ContinuousClock.now
                        let text = try await parakeet.transcribe(clip.samples, words: starter)
                        finals.append(ms(started.duration(to: .now)))
                        if run == 0 { transcript = text }
                    } else if let model, let key {
                        let result = try await Deepgram(key: key, model: model, keyterms: keyterms)
                            .transcribe(clip.samples)
                        connects.append(ms(result.connect))
                        if let final = result.final { finals.append(ms(final)) } else { failures += 1 }
                        if result.unflagged { unflagged += 1 }
                        if let eager = result.eager { eagers.append(ms(eager)) }
                        if run == 0 { transcript = result.transcript }
                    }
                } catch {
                    failures += 1
                    print("  \(clip.prompt.id) run \(run + 1): \(error)")
                }
            }
            // What Morse would paste: the same spelling and text rules, no cleanup.
            let pipeline = Pipeline(speech: Heard(text: transcript), starter: starter)
            let dictation = try await pipeline.run(clip.samples, context: Context(place: clip.place), mode: .dictate)
            let pasted: String =
                switch dictation.outcome {
                case .paste(let text): text
                case .skip: ""
                }
            let errors = Score.wordErrors(heard: pasted, expected: clip.prompt.expected)
            let raw = Score.wordErrors(heard: transcript, expected: clip.prompt.say ?? "")
            let missing = Score.missingCodeWords(in: pasted, codeWords: clip.prompt.codeWords)
            measurements.append(
                Measurement(
                    provider: provider, clip: clip.prompt.id, set: clip.set, seconds: clip.seconds,
                    connectMs: connects, finalMs: finals, eagerMs: eagers, firstMs: firsts, failures: failures,
                    unflagged: unflagged, transcript: transcript, pasted: pasted, expected: clip.prompt.expected,
                    rawWordErrors: raw.errors, rawWords: raw.words, wordErrors: errors.errors, words: errors.words, missingCodeWords: missing,
                    codeWords: clip.prompt.codeWords.count))
            print(
                "  \(clip.prompt.id): p50 \(format(percentile(finals, 0.5))) ms, "
                    + "\(errors.errors)/\(errors.words) words wrong\(missing.isEmpty ? "" : ", missed \(missing.joined(separator: ", "))")"
            )
        }
        if parakeet != nil || engine != nil {
            peaks[provider] = engine?.peakMegabytes() ?? Memory.peakMegabytes(pid: getpid())
        }
        engine?.stop()
    }

    print("\nEnd of audio → final text, all runs of all clips (ms). Accuracy on what Morse would paste.\n")
    print(
        "provider             p50    p90    max  fails  connect p50  eager p50  first p50  peak MB  raw word acc  word acc  code-word prompts"
    )
    for provider in providers {
        let mine = measurements.filter { $0.provider == provider }
        let finals = mine.flatMap(\.finalMs)
        let connects = mine.flatMap(\.connectMs)
        let eagers = mine.flatMap(\.eagerMs)
        let firsts = mine.flatMap(\.firstMs)
        let rawErrors = mine.map(\.rawWordErrors).reduce(0, +)
        let rawWords = mine.map(\.rawWords).reduce(0, +)
        let errors = mine.map(\.wordErrors).reduce(0, +)
        let words = mine.map(\.words).reduce(0, +)
        let coded = mine.filter { $0.codeWords > 0 }
        let right = coded.filter { $0.missingCodeWords.isEmpty }.count
        let line = [
            provider.padding(toLength: 19, withPad: " ", startingAt: 0),
            format(percentile(finals, 0.5)).leftPad(5), format(percentile(finals, 0.9)).leftPad(6),
            format(finals.max()).leftPad(6), String(mine.map(\.failures).reduce(0, +)).leftPad(6),
            format(percentile(connects, 0.5)).leftPad(12), format(percentile(eagers, 0.5)).leftPad(10),
            format(percentile(firsts, 0.5)).leftPad(10), format(peaks[provider]).leftPad(8),
            String(format: "%.1f%%", 100 * (1 - Double(rawErrors) / Double(max(rawWords, 1)))).leftPad(13),
            String(format: "%.1f%%", 100 * (1 - Double(errors) / Double(max(words, 1)))).leftPad(9),
            "\(right)/\(coded.count)".leftPad(18),
        ].joined(separator: " ")
        print(line)
    }

    if let jsonPath {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(measurements).write(to: resolve(jsonPath))
        print("\nEvery run: \(resolve(jsonPath).path)")
    }
}

extension String {
    func leftPad(_ width: Int) -> String {
        count >= width ? self : String(repeating: " ", count: width - count) + self
    }
}

do {
    try await main()
} catch {
    FileHandle.standardError.write(Data("speech-bench: \(error)\n".utf8))
    exit(1)
}
