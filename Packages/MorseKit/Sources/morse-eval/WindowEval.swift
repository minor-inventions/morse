import Foundation
import MorseCore
import MorseDictation
import MorseSpeech
import MorseText

private struct WindowTrial: Encodable {
    let baseline, previous, packages, exact, fuzzy, aliases, combined: String
    let production, terms: [String]
    let boosted: Bool
}

/// Compare spelling at the same stage as the Blood runner, before any cleanup or code rules.
func windowEval(_ list: String?, model: String) async throws {
    guard let list else { throw Failure(description: "--window-eval needs a file that lists clips") }
    let base = WordList.starter.filteringAmbiguousPhrases(in: .prose)
    let speech = try await SpeechEngines.load(id: model, requiringCheckerFor: base)
    let pipeline = Pipeline(speech: speech, starter: .starter)
    let plain = ParakeetSpeech.boostTerms(for: base)
    let paths = try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n")
    let encoder = JSONEncoder()
    for path in paths {
        let clip = try samples(String(path))
        let speaking = Audio.holds(clip) == .speech
        func hear(_ words: WordList) async throws -> String {
            guard speaking else { return "" }
            let text = try await speech.transcribe(clip, words: words)
            return pipeline.heard(text, place: .prose)
        }
        let raw = try await hear(base)
        for side in ["help", "trap"] {
            let context = try String(contentsOfFile: "\(path).\(side)", encoding: .utf8)
            let old = WordList.starter.adding(.previousWindow(context)).filteringAmbiguousPhrases(in: .prose)
            let production = WordList.window(context).filteringAmbiguousPhrases(in: .prose).windowSpellings(for: raw)
            let packages = base.adding(production)
            let hints = WordList.expandedWindow(context).filteringAmbiguousPhrases(in: .prose)
            let words = base.adding(hints)
            let boosted = speaking && model != "cohere-nano" && ParakeetSpeech.boostTerms(for: words) != plain
            let other = boosted ? try await hear(words) : raw
            let trial = WindowTrial(
                baseline: base.spell(raw), previous: old.spell(raw), packages: packages.spell(raw),
                exact: words.spell(raw),
                fuzzy: hints.guesses(in: raw).adding(words).spell(raw), aliases: words.spell(other),
                combined: hints.guesses(in: other).adding(words).spell(other),
                production: production.entries.map(\.written), terms: hints.entries.map(\.written), boosted: boosted)
            print(String(decoding: try encoder.encode(trial), as: UTF8.self))
        }
    }
}
