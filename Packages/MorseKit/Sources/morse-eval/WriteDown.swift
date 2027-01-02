import Foundation
import MorseCore
import MorseDictation
import MorseSpeech

/// For `just dictation-eval` (scripts/dictation_eval.py). `list` names a clip on each line: 16 kHz mono,
/// 16-bit. Prints how many milliseconds each took and what Morse would paste in a document, without
/// cleanup or anyone's own words.
func writeDown(_ list: String?, model: String) async throws {
    guard let list else { throw Failure(description: "--write-down needs a file that lists clips") }
    let speech = try await SpeechEngines.load(
        id: model, requiringCheckerFor: .starter.filteringAmbiguousPhrases(in: .prose))
    let pipeline = Pipeline(speech: speech, starter: .starter)
    let context = Context(place: .prose)
    var clips = try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n").map(String.init)[...]
    // The first take after loading is slow, and in the app it's never the user's.
    if let first = clips.first { _ = try await pipeline.run(samples(first), context: context, mode: .dictate) }
    while let path = clips.popFirst() {
        let clip = try samples(path)
        let prepared = await pipeline.prepare(context)
        let started = ContinuousClock.now
        let dictation = try await pipeline.run(clip, prepared: prepared, mode: .dictate)
        let took = started.duration(to: .now).milliseconds
        var text = ""
        if case .paste(let heard) = dictation.outcome { text = heard }
        print("\(took)\t\(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))")
    }
}

func samples(_ path: String) throws -> [Float] {
    try Data(contentsOf: URL(fileURLWithPath: path)).withUnsafeBytes { bytes in
        bytes.bindMemory(to: Int16.self).map { Float($0) / 32_768 }
    }
}
