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
    // Only the assistant's mode routes a question; `.dictate` never does.
    case .ask(let text): return text
    case .skip: return ""
    }
}
