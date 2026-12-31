import Foundation
import MorseCore
import MorseDictation
import MorseEval
import MorseSpeech
import MorseText

// Compare cleanups on the same words, so a difference is the cleanup's and not the speech model's.
// `--hear` writes down what the speech model said, once. `--replay` puts those lines through the
// pipeline as the app would, with any cleanup. `--check` runs Morse's checks on replies written
// elsewhere. One JSON object per line, in and out. The output holds what was said: keep it out of
// the repo.

private struct Line: Codable {
    let id: String
    /// `--hear`: a .wav, or a 16 kHz mono 16-bit .pcm. Otherwise what the speech model said.
    let said: String
    /// Missing means prose.
    var place: String?
    /// `--check`: what another cleanup made of `said`.
    var reply: String?

    var context: Context { Context(place: place.flatMap(Place.init(rawValue:)) ?? .prose) }

    static func read(_ path: String?) throws -> [Line] {
        guard let path else { throw Failure(description: "Name a file with a JSON object on each line") }
        return try String(contentsOf: evaluationURL(path), encoding: .utf8).split(separator: "\n").map {
            try JSONDecoder().decode(Line.self, from: Data($0.utf8))
        }
    }
}

private struct Replayed: Encodable {
    let id, said, text, cleanup: String
    let ms: Double
    let signals: [String]
    /// The reply Morse's checks turned down.
    let refused: String?
}

private struct Checked: Encodable {
    let id: String
    let keepsContent: Bool
    let changedMeaning: String?
}

/// Says a saved line instead of listening.
private struct SavedSpeech: SpeechToText {
    let name = "saved"
    let said: String
    let style: TextRules
    func transcribe(_ samples: [Float]) async throws -> String { said }
}

private func write(_ value: some Encodable) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    FileHandle.standardOutput.write(try encoder.encode(value) + Data("\n".utf8))
}

func hear(_ path: String?, model: String) async throws {
    let clips = try Line.read(path)
    let speech = try await SpeechEngines.load(id: model)
    let pipeline = Pipeline(speech: speech, starter: .starter)
    for clip in clips {
        let words = pipeline.words(for: clip.context)
        await speech.prepare(words: words)
        let audio =
            clip.said.hasSuffix(".pcm") ? try samples(clip.said) : try Clip.read(URL(fileURLWithPath: clip.said))
        try write(Line(id: clip.id, said: try await speech.transcribe(audio, words: words), place: clip.place))
    }
}

func replay(_ path: String?, model: String, cleanup: (any Cleanup)?) async throws {
    let style: TextRules = SpeechModel(id: model)?.engine == .cohere ? .cohere : .ultra
    // Loud enough that the pipeline listens to it.
    let sound = [Float](repeating: 0.1, count: Audio.sampleRate)
    for line in try Line.read(path) where !line.said.isEmpty {
        let pipeline = Pipeline(speech: SavedSpeech(said: line.said, style: style), starter: .starter, cleanup: cleanup)
        let prepared = await pipeline.prepare(line.context)
        let started = ContinuousClock.now
        let dictation = try await pipeline.run(
            sound, prepared: prepared, mode: cleanup == nil ? .dictate : .clean, allowInlineEdit: true)
        let took = started.duration(to: .now)
        var text = ""
        if case .paste(let pasted) = dictation.outcome { text = pasted }
        let outcome =
            switch dictation.cleanup {
            case .cleaned: "cleaned"
            case .notNeeded: "not needed"
            case .failed(let error): "failed: \(error)"
            case nil: "none"
            }
        try write(
            Replayed(
                id: line.id, said: line.said, text: text, cleanup: outcome, ms: took / .milliseconds(1),
                signals: dictation.cleanupSignals.sorted().map(\.rawValue),
                refused: refusedReply.withLock { $0.take() }))
    }
}

func check(_ path: String?) throws {
    for line in try Line.read(path) {
        guard let reply = line.reply else { throw Failure(description: "\(line.id) has no reply") }
        try write(
            Checked(
                id: line.id, keepsContent: CleanupGate.keepsLocalContent(from: line.said, to: reply),
                changedMeaning: MeaningGuard.change(from: line.said, to: reply, in: line.context.place)?.rawValue))
    }
}
