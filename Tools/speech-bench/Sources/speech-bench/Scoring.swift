import MorseCodeWords
import MorseContext
import MorseCore
import MorseEval
import MorsePipeline

/// One text scored as `just eval` scores it.
struct Split: Codable {
    var text: String
    var errors: Int
    var words: Int
    var plainErrors: Int
    var plainWords: Int
    var codeErrors: Int
    var codeWordWords: Int
    var missing: [String]
    var writtenWrong: Int
    var misheard: Int

    init(_ text: String, prompt: Prompt) {
        self.text = text
        let all = Score.wordErrors(heard: text, expected: prompt.expected)
        let split = Score.split(heard: text, expected: prompt.expected, codeWords: prompt.codeWords)
        let misses = prompt.codeWords.compactMap { Score.miss($0, in: text) }
        errors = all.errors
        words = all.words
        plainErrors = split.plain.errors
        plainWords = split.plain.words
        codeErrors = split.code.errors
        codeWordWords = split.code.words
        missing = Score.missingCodeWords(in: text, codeWords: prompt.codeWords)
        writtenWrong = misses.filter { $0 == .writtenWrong }.count
        misheard = misses.filter { $0 == .misheard }.count
    }
}

/// What the pipeline would paste for `transcript`, with the given stages.
func pasted(
    _ transcript: String, clip: Clip, starter: WordList, rules: TextRules, codeWords: TextRules, names: WordList = .empty
) async throws -> String {
    let pipeline = Pipeline(speech: Heard(text: transcript), starter: starter, rules: rules, codeWords: codeWords)
    let dictation = try await pipeline.run(clip.samples, context: Context(place: clip.place, words: names), mode: .dictate)
    switch dictation.outcome {
    case .paste(let text): return text
    // Only a run given a `Handoff` hands text off; this one never does.
    case .handedOff(let text): return text
    case .skip: return ""
    }
}

/// One clip's transcript scored every way `just eval` and the scoreboard score it. Timings
/// are left empty for the caller to fill.
func score(_ transcript: String, provider: String, clip: Clip, starter: WordList, names: WordList?) async throws
    -> Measurement
{
    // What Morse would paste: the same spelling and text rules, no cleanup.
    let text = try await pasted(transcript, clip: clip, starter: starter, rules: .standard, codeWords: CodeWords.standard)
    let ruled = try await pasted(transcript, clip: clip, starter: starter, rules: .standard, codeWords: .none)
    let bare = try await pasted(transcript, clip: clip, starter: .empty, rules: .none, codeWords: .none)
    let named: String? =
        if let names {
            try await pasted(
                transcript, clip: clip, starter: starter, rules: .standard, codeWords: CodeWords.standard, names: names)
        } else { nil }
    let errors = Score.wordErrors(heard: text, expected: clip.prompt.expected)
    let raw = Score.wordErrors(heard: transcript, expected: clip.prompt.say ?? "")
    return Measurement(
        provider: provider, clip: clip.prompt.id, set: clip.set, seconds: clip.seconds, connectMs: [], finalMs: [],
        eagerMs: [], firstMs: [], failures: 0, unflagged: 0, transcript: transcript, pasted: text,
        expected: clip.prompt.expected, rawWordErrors: raw.errors, rawWords: raw.words, wordErrors: errors.errors,
        words: errors.words, missingCodeWords: Score.missingCodeWords(in: text, codeWords: clip.prompt.codeWords),
        codeWords: clip.prompt.codeWords.count, raw: Split(bare, prompt: clip.prompt),
        rules: Split(ruled, prompt: clip.prompt), full: Split(text, prompt: clip.prompt),
        names: named.map { Split($0, prompt: clip.prompt) })
}
