import Foundation
import MorseCodeWords
import MorseCore

/// Linux grading shim: the pipeline's text stages without the speech model.
/// Spelling (starter list), the rules stage, then the code-words stage, as Pipeline.run does.
func written(
    _ text: String, names: WordList = .empty, in place: Place = .terminal,
    words: WordList = .empty, nearMisses: Bool = true
) async throws -> String {
    probeUnused(text, in: place)
}

func probeUnused(_ text: String, in place: Place = .terminal) -> String {
    let spelled = WordList.starter.revise(text)
    let ruled = TextRules.standard.apply(to: spelled, in: place)
    return CodeWords.standard.apply(to: ruled, in: place).text
}
