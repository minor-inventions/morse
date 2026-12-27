import FluidAudio
import Foundation
import MorseCore

/// FluidAudio's vocabulary boosting, asked only about the words that could matter.
///
/// `hasCTCRescoringCandidates` compares every listed term with every word, and rebuilds a
/// character set each time, while the user waits for their text. It only says yes near a word
/// spelled much like a listed term, so Morse finds those places itself and shows FluidAudio only
/// them. Every rule about what counts as a candidate stays FluidAudio's: when Morse finds a place
/// that turns out not to count, FluidAudio still says no. Correcting the text compares everything
/// again, so that is shown only those places too. `WordCheckTests` and `WordCheckRescoreTests` hold
/// the answers together, so a FluidAudio update that changes the rules fails there.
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
    /// Seconds around a match that FluidAudio listens to: its margin, and more than rounding to
    /// frames can add.
    private let earshot: Double
    /// The most words by which a listed term can reach past one of its words.
    private let overlap: Int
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
        earshot = session.thresholds.marginSeconds + 0.25
        overlap = max(longestTerm - 1, 0)
        after = Self.longestMatch - 1 + overlap
        alwaysListens = session.hasCTCRescoringCandidates(text: "", tokenTimings: [Heard.gap(at: 0)])
    }

    /// FluidAudio's own answer to whether rescoring has anything to check.
    func hasCandidates(text: String, tokenTimings: [TokenTiming]) -> Bool {
        guard !alwaysListens else { return !tokenTimings.isEmpty }
        guard let heard = Heard(tokenTimings) else {
            return session.hasCTCRescoringCandidates(text: text, tokenTimings: tokenTimings)
        }
        return hasCandidates(text: text, heard: heard, starts: starts(in: heard))
    }

    private func hasCandidates(text: String, heard: Heard, starts: [Int]) -> Bool {
        guard !starts.isEmpty else { return false }
        return session.hasCTCRescoringCandidates(
            text: text, tokenTimings: heard.timings(of: places(around: starts, in: heard.normalized)))
    }

    /// FluidAudio's corrected text, or nil if it changes nothing.
    func corrected(text: String, tokenTimings: [TokenTiming], audio: [Float]) async -> String? {
        await corrected(text: text, tokenTimings: tokenTimings) {
            await session.rescore(text: text, tokenTimings: $0, audioSamples: audio)
        }
    }

    /// `rescore` is FluidAudio's rescoring of this text's audio against the words it's shown.
    func corrected(
        text: String, tokenTimings: [TokenTiming],
        rescore: ([TokenTiming]) async -> VocabularyRescorer.RescoreOutput?
    ) async -> String? {
        func whole() async -> String? {
            guard hasCandidates(text: text, tokenTimings: tokenTimings), let result = await rescore(tokenTimings),
                result.wasModified
            else { return nil }
            return result.text
        }
        // With few terms, what FluidAudio hears can land on any word.
        guard !alwaysListens, let heard = Heard(tokenTimings), heard.isInOrder else { return await whole() }
        let starts = starts(in: heard)
        guard hasCandidates(text: text, heard: heard, starts: starts) else { return nil }
        let places = soundPlaces(around: starts, in: heard)
        guard let result = await rescore(heard.timings(of: places)), result.wasModified else { return nil }
        // Never expected: a marker went missing, so the parts can't be put back.
        guard let text = heard.text(replacing: places, with: result.text) else { return await whole() }
        return text
    }

    private func starts(in heard: Heard) -> [Int] {
        starts(in: heard.normalized, settled: heard.words.contains { $0.text.contains(Self.curly) } ? [] : settled)
    }

    /// The words where something spelled like a listed term could start. `heard` is normalized.
    func starts(in heard: [String], settled: Set<String>) -> [Int] {
        heard.indices.filter { isNear(heard[$0...].prefix(Self.longestMatch), settled: settled) }
    }

    /// The words FluidAudio reads to decide whether there is a match at these places.
    func places(around starts: [Int], in heard: [String]) -> IndexSet {
        var near = IndexSet()
        for start in starts { near.insert(integersIn: max(0, start - before)..<min(heard.count, start + after + 1)) }
        // One hyphenated word anywhere makes FluidAudio try shorter matches everywhere.
        if !near.isEmpty, let joined = heard.firstIndex(where: { $0.split(separator: "-").count > 1 }) {
            near.insert(joined)
        }
        return near
    }

    /// Those words, and any said close enough to change where FluidAudio listens. It listens
    /// around a match, but not to a listed name it already recognized there.
    private func soundPlaces(around starts: [Int], in heard: Heard) -> IndexSet {
        var near = places(around: starts, in: heard.normalized)
        let words = heard.words
        for start in starts {
            var first = start
            while first > 0, words[first - 1].end >= words[start].start - earshot { first -= 1 }
            var last = min(start + Self.longestMatch, words.count) - 1
            let end = words[last].end + earshot
            while last + 1 < words.count, words[last + 1].start <= end { last += 1 }
            // The rest of a name that is only partly that close.
            near.insert(integersIn: max(0, first - overlap)...min(words.count - 1, last + overlap))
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

    /// The most words FluidAudio matches with one term.
    private static let longestMatch = 4
    private static let curly: Character = "’"

    /// A transcript as FluidAudio reads it, word by word.
    struct Heard {
        struct Word {
            var text: String
            var start: Double
            var end: Double
            /// The least sure letter or digit.
            var confidence: Float
        }

        let words: [Word]
        let normalized: [String]

        /// Nil if a word wouldn't come back out of a timing as it went in.
        init?(_ timings: [TokenTiming]) {
            words = Self.words(from: timings)
            guard
                words.allSatisfy({
                    let token = Self.timing($0).token
                    return isWordBoundary(token) && stripWordBoundaryPrefix(token) == $0.text && $0.text != Self.marker
                })
            else { return nil }
            normalized = words.map { WordCheck.normalized($0.text) }
        }

        /// Whether each word starts and ends no earlier than the one before.
        var isInOrder: Bool {
            words.allSatisfy { $0.start <= $0.end }
                && zip(words, words.dropFirst()).allSatisfy { $0.start <= $1.start && $0.end <= $1.end }
        }

        /// The words the model's pieces spell.
        private static func words(from timings: [TokenTiming]) -> [Word] {
            var words: [Word] = []
            var word = Word(text: "", start: 0, end: 0, confidence: .infinity)
            for timing in timings where !["", "<blank>", "<pad>"].contains(timing.token) {
                if word.text.isEmpty || isWordBoundary(timing.token) {
                    words.append(word)
                    word = Word(
                        text: stripWordBoundaryPrefix(timing.token), start: timing.startTime, end: 0,
                        confidence: .infinity)
                } else {
                    word.text += timing.token
                }
                word.end = timing.endTime
                if timing.token.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) {
                    word.confidence = min(word.confidence, timing.confidence)
                }
            }
            words.append(word)
            return words.compactMap {
                var word = $0
                word.text = word.text.trimmingCharacters(in: .whitespaces)
                return word.text.isEmpty ? nil : word
            }
        }

        private static func timing(_ word: Word) -> TokenTiming {
            TokenTiming(
                token: " " + word.text, tokenId: 0, startTime: word.start, endTime: word.end,
                confidence: word.confidence)
        }

        // MARK: Parts of it

        /// Something no speech model writes, which FluidAudio reads as an empty word.
        private static let marker = "⁂"
        /// Places apart in the text stay apart: no match spans this many empty words.
        private static let markers = Array(repeating: marker, count: WordCheck.longestMatch)

        static func gap(at time: Double) -> TokenTiming {
            timing(Word(text: marker, start: time, end: time, confidence: 1))
        }

        /// These words, with a gap wherever some are left out between them.
        func timings(of places: IndexSet) -> [TokenTiming] {
            var shown: [TokenTiming] = []
            for run in places.rangeView {
                if let last = shown.last { shown += Self.markers.map { _ in Self.gap(at: last.endTime) } }
                shown += words[run].map(Self.timing)
            }
            return shown
        }

        /// All the words, as FluidAudio joins them, with `corrected` in these places.
        func text(replacing places: IndexSet, with corrected: String) -> String? {
            let runs = Array(places.rangeView)
            let parts = corrected.components(separatedBy: " " + Self.markers.joined(separator: " ") + " ")
            guard parts.count == runs.count else { return nil }
            var result: [String] = []
            var next = 0
            for (run, part) in zip(runs, parts) {
                result += words[next..<run.lowerBound].map(\.text) + [part]
                next = run.upperBound
            }
            return (result + words[next...].map(\.text)).joined(separator: " ")
        }
    }
}
