@preconcurrency import FluidAudio
import Foundation
import MorseCore
import MorseEval
import MorseSpeech
import MorseText

/// Cohere Transcribe 2.0 (2B) and 2.0 Nano (450M) on Core ML, through FluidAudio's
/// `CoherePipeline` (0.18.6). Research only: the app doesn't link this.
///
/// Providers are named `cohere-<nano|2b>-<clean|verbatim>[-auto]`: the checkpoint, the
/// transcript mode, and `-auto` to let the model detect the language instead of passing
/// English. The model files come from `research/asr-cohere/fetch.py`, at a fixed commit,
/// checked against Hugging Face's hashes; this never downloads anything itself.
struct Cohere: LocalEngine {
    let pipeline: CoherePipeline
    let models: CoherePipeline.LoadedModels
    let mode: CohereAsrConfig.TranscriptMode
    let language: CohereAsrConfig.Language?

    /// Where fetch.py puts each build: repo, commit, subfolder.
    static let builds: [String: (repo: String, commit: String, folder: String, model: CohereAsrConfig.Model)] = [
        "nano": (
            "FluidInference/cohere-transcribe-2.0-nano-coreml", "98f452ae43451bd13c66d9a9ef697f439c5e8a61", "q8",
            .transcribe2Nano
        ),
        "2b": (
            "FluidInference/cohere-transcribe-2.0-coreml", "ac0591f6573091690500983ac4645e098f51cecc", "f16",
            .transcribe2
        ),
    ]

    static func handles(_ provider: String) -> Bool { parse(provider) != nil }

    static func parse(_ provider: String) -> (size: String, mode: CohereAsrConfig.TranscriptMode, auto: Bool)? {
        let parts = provider.split(separator: "-").map(String.init)
        guard parts.count >= 3, parts[0] == "cohere", builds[parts[1]] != nil,
            let mode = CohereAsrConfig.TranscriptMode(rawValue: parts[2])
        else { return nil }
        return (parts[1], mode, parts.count == 4 && parts[3] == "auto")
    }

    static func load(_ provider: String) async throws -> Cohere {
        guard let (size, mode, auto) = parse(provider), let build = builds[size] else {
            throw Failure(description: "Unknown Cohere provider \(provider)")
        }
        let folder = evaluationURL(
            ".build/speech-bench/models/pinned/\(build.repo)/\(build.commit)/\(build.folder)")
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("vocab.json").path) else {
            throw Failure(
                description: "No \(size) model at \(folder.path). Run: python3 -I research/asr-cohere/fetch.py")
        }
        let models = try await CoherePipeline.loadModels(
            encoderDir: folder, decoderDir: folder, vocabDir: folder, model: build.model)
        return Cohere(pipeline: CoherePipeline(), models: models, mode: mode, language: auto ? nil : .english)
    }

    func run(samples: [Float], wav: URL) async throws -> LocalRun {
        let started = ContinuousClock.now
        let result = try await pipeline.transcribe(
            audio: samples, models: models, language: language, transcriptMode: mode)
        return LocalRun(text: result.text, final: ms(started.duration(to: .now)))
    }
}

/// Parakeet as the app runs it: FluidAudio, Parakeet Ultra, the word checker listening
/// for the starter list's words (`--providers parakeet`), or without it (`parakeet-plain`).
/// Until 2026-12-30 both ran Parakeet Clean, so older results don't compare with new ones.
struct Parakeet: LocalEngine {
    let speech: ParakeetSpeech
    let words: WordList

    static func load(boosting: Bool, words: WordList) async throws -> Parakeet {
        let speech = try await ParakeetSpeech.load(.ultra, boosting: boosting)
        await speech.prepare(words: words)
        return Parakeet(speech: speech, words: words)
    }

    func run(samples: [Float], wav: URL) async throws -> LocalRun {
        let started = ContinuousClock.now
        let text = try await speech.transcribe(samples, words: words)
        return LocalRun(text: text, final: ms(started.duration(to: .now)))
    }
}

/// Replays the transcripts a model wrote in an earlier run (`replay:<json>`), to score them
/// again with different text stages (`--names`) without running the model. Timings are
/// meaningless; it's for accuracy only. Parakeet's word checker would also listen for the
/// names around, so a Parakeet replay with `--names` scores a little worse than `just eval`.
struct Replay: LocalEngine {
    let transcripts: [String: String]

    init(json: URL) throws {
        struct Row: Decodable {
            let clip: String
            let set: String
            let transcript: String
        }
        // By prompt id for `say` clips, and by "<set>-<id>" for recorded variants (fast.py).
        let rows = try JSONDecoder().decode([Row].self, from: Data(contentsOf: json))
        transcripts = Dictionary(
            rows.flatMap { [($0.clip, $0.transcript), ("\($0.set)-\($0.clip)", $0.transcript)] },
            uniquingKeysWith: { first, _ in first })
    }

    func run(samples: [Float], wav: URL) async throws -> LocalRun {
        let clip = wav.deletingPathExtension().lastPathComponent
        guard let text = transcripts[clip] else { throw Failure(description: "No transcript for \(clip)") }
        return LocalRun(text: text, final: 0)
    }
}
