import FluidAudio
import Foundation
import MorseCore

/// FluidAudio's vocabulary boosting, asked only about the words that could matter.
///
/// `hasCTCRescoringCandidates` compares every listed term with every word, and rebuilds a
/// character set each time, while the user waits for their text. It only says yes near a word
/// spelled much like a listed term, so Morse finds those places itself and shows FluidAudio only
/// them. Every rule about what counts as a candidate stays FluidAudio's: when Morse finds a place
/// that turns out not to count, FluidAudio still says no. `WordCheckTests` holds the two answers
/// together, so a FluidAudio update that changes the rules fails there.
struct WordCheck: Sendable {
    let session: VocabularyBoostingSession
    /// The listed terms as FluidAudio compares them: against words run together
    /// ("para keet"), or against a phrase.
    private let words: [Spelling]
    private let phrases: [Spelling]
    /// Terms as written. Words that already spell one are right, so FluidAudio leaves them alone.
    /// Empty when that isn't certain: with aliases, or curly apostrophes, which it reads two ways.
    private let settled: Set<String>
    /// How similar FluidAudio asks a term to be, at the least. Its other rules only ask for more.
    private let similarity: Float
    /// The words FluidAudio may look at around the first word of a match: the rest of the
    /// match, and any listed phrase that overlaps it.
    private let before: Int
    private let after: Int
    /// With few terms, FluidAudio listens for them whatever was written.
    private let alwaysListens: Bool

    /// `similarity` is the threshold the session was made with. No term may ask for less.
    init(session: VocabularyBoostingSession, similarity: Float) {
        self.session = session
        self.similarity = similarity
        let terms = session.vocabulary.terms
        let spellings = terms.flatMap { [$0.text] + ($0.aliases ?? []) }.map(Self.normalized).filter { !$0.isEmpty }
        words = spellings.filter { !$0.contains(" ") }.map(Spelling.init)
        phrases = spellings.filter { $0.contains(" ") }.map(Spelling.init)
        let certain = terms.allSatisfy { ($0.aliases ?? []).isEmpty && !$0.text.contains(Self.curly) }
        settled = certain ? Set(spellings) : []
        let longestTerm = terms.map { $0.text.split(whereSeparator: \.isWhitespace).count }.max() ?? 0
        before = max(longestTerm, Self.longestMatch) - 1
        after = Self.longestMatch - 1 + max(longestTerm - 1, 0)
        alwaysListens = session.hasCTCRescoringCandidates(text: "", tokenTimings: [Self.timing(Self.gap)])
    }

    /// FluidAudio's own answer to whether rescoring has anything to check.
    func hasCandidates(text: String, tokenTimings: [TokenTiming]) -> Bool {
        guard !alwaysListens else { return !tokenTimings.isEmpty }
        let heard = Self.words(from: tokenTimings)
        let timings = heard.map(Self.timing)
        // A word that wouldn't come back out of a timing as it went in: ask about everything.
        guard zip(heard, timings).allSatisfy({ isWordBoundary($1.token) && stripWordBoundaryPrefix($1.token) == $0 })
        else { return session.hasCTCRescoringCandidates(text: text, tokenTimings: tokenTimings) }

        let near = places(
            in: heard.map(Self.normalized), settled: heard.contains { $0.contains(Self.curly) } ? [] : settled)
        guard !near.isEmpty else { return false }
        // Places apart in the text stay apart: no match spans this many empty words.
        let gap = Array(repeating: Self.timing(Self.gap), count: Self.longestMatch)
        let shown = near.rangeView.map { Array(timings[$0]) }.joined(separator: gap)
        return session.hasCTCRescoringCandidates(text: text, tokenTimings: Array(shown))
    }

    /// The words close to something spelled like a listed term. `heard` is normalized.
    func places(in heard: [String], settled: Set<String>) -> IndexSet {
        var near = IndexSet()
        for start in heard.indices where isNear(heard[start...].prefix(Self.longestMatch), settled: settled) {
            near.insert(integersIn: max(0, start - before)..<min(heard.count, start + after + 1))
        }
        // One hyphenated word anywhere makes FluidAudio try shorter matches everywhere.
        if !near.isEmpty, let joined = heard.firstIndex(where: { $0.split(separator: "-").count > 1 }) {
            near.insert(joined)
        }
        return near
    }

    /// Whether a match could start at the first of these words.
    private func isNear(_ heard: ArraySlice<String>, settled: Set<String>) -> Bool {
        if let first = heard.first, !settled.contains(first) {
            var together = ""
            for word in heard {
                guard !word.isEmpty else { break }
                together += word
                if isNear(together, words) { return true }
            }
        }
        guard !phrases.isEmpty else { return false }
        var phrase = ""
        for word in heard where !word.isEmpty {
            phrase += phrase.isEmpty ? word : " " + word
            if !settled.contains(phrase), isNear(phrase, phrases) { return true }
        }
        return false
    }

    private func isNear(_ text: String, _ terms: [Spelling]) -> Bool {
        let heard = Spelling(text)
        return terms.contains { term in
            let longest = max(heard.letters.count, term.letters.count)
            // FluidAudio's own sum, in its own order, so rounding agrees.
            func passes(_ edits: Int) -> Bool { 1 - Float(edits) / Float(longest) >= similarity }
            guard passes(heard.fewestEdits(to: term)) else { return false }
            // One edit past the most that could pass, so every distance that passes is exact.
            let limit = Int((1 - similarity) * Float(longest)) + 1
            return passes(editDistance(heard.letters, term.letters, limit: limit))
        }
    }

    /// A word or phrase, ready to compare.
    private struct Spelling {
        /// Each letter's hash: quick to compare, and the same however the letter is written
        /// (é as one scalar or two). Two letters sharing one would only make words look closer.
        let letters: [Int]
        /// One bit for each letter used. Two letters may share a bit.
        private let used: UInt64

        init(_ text: String) {
            letters = text.map { $0.asciiValue.map(Int.init) ?? $0.hashValue }
            used = letters.reduce(0) { $0 | 1 << UInt64($1 & 63) }
        }

        /// Never more than the real edit distance: a letter the other lacks takes an edit.
        func fewestEdits(to other: Spelling) -> Int {
            max(
                abs(letters.count - other.letters.count), (used & ~other.used).nonzeroBitCount,
                (other.used & ~used).nonzeroBitCount)
        }
    }

    // MARK: - FluidAudio's reading of a transcript

    // These two follow FluidAudio's internal `normalizeForSimilarity` and `buildWordTimings`
    // (Apache-2.0, https://github.com/FluidInference/FluidAudio), with the character set built once.

    private static let kept = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'-"))

    /// Lowercase letters, digits, apostrophes and hyphens, with single spaces between words.
    static func normalized(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var space = false
        for scalar in text.lowercased().unicodeScalars {
            if kept.contains(scalar) {
                if space, !result.isEmpty { result.append(" ") }
                space = false
                result.append(scalar)
            } else if scalar == " " || scalar == "\t" || scalar == "\n" {
                space = true
            }
        }
        return String(result)
    }

    /// The words the model's pieces spell.
    static func words(from timings: [TokenTiming]) -> [String] {
        var words: [String] = []
        var word = ""
        for token in timings.lazy.map(\.token) where !token.isEmpty && token != "<blank>" && token != "<pad>" {
            if word.isEmpty || isWordBoundary(token) {
                words.append(word)
                word = stripWordBoundaryPrefix(token)
            } else {
                word += token
            }
        }
        words.append(word)
        return words.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The most words FluidAudio matches with one term.
    private static let longestMatch = 4
    private static let curly: Character = "’"
    /// A word FluidAudio reads as empty.
    private static let gap = "."

    /// Only the word matters: this check doesn't look at times.
    private static func timing(_ word: String) -> TokenTiming {
        TokenTiming(token: " " + word, tokenId: 0, startTime: 0, endTime: 0, confidence: 1)
    }
}
