import CoreML
import FluidAudio
import Foundation
import Testing

@testable import MorseSpeech

/// Correcting only the words near a listed term, against FluidAudio correcting the whole text.
/// The scoring is FluidAudio's own; only the sounds it scores are made up, so no model is needed.
@Suite struct WordCheckRescoreTests {
    @Test("Correcting only the near words gives the text FluidAudio gives for all of them", arguments: 0..<12)
    func agrees(seed: Int) async throws {
        var made = MadeUpSpeech(seed: UInt64(seed))
        let speech = try await made.list()
        var corrected = 0
        for _ in 0..<12 {
            let take = made.take(speech)
            let expected = speech.whole(take)
            let result = await speech.near(take)
            #expect(result == expected, "\(take.timings.map(\.token)) with \(speech.terms)")
            corrected += expected == nil ? 0 : 1
        }
        #expect(corrected > 0)
    }

    @Test("Only the words near a listed term are shown again")
    func showsLittle() async throws {
        var made = MadeUpSpeech(seed: 1)
        let speech = try await made.list(["parakeet speech"] + (0..<20).map { "zzyzx\($0)" })
        var words = Array(repeating: "ordinary", count: 500)
        words.replaceSubrange(250..<252, with: ["parapet", "speech"])
        let timings = words.enumerated().map { index, word in
            TokenTiming(
                token: " " + word, tokenId: 0, startTime: Double(index) * 0.32, endTime: Double(index) * 0.32 + 0.24,
                confidence: 1)
        }
        var shown = 0
        _ = await speech.check.corrected(text: "", tokenTimings: timings) {
            shown = $0.count
            return nil
        }
        #expect((2...20).contains(shown))
    }
}

/// Listed terms, takes that nearly say them, and sounds that sometimes match.
struct MadeUpSpeech {
    /// Letters are the pieces, so a word's score depends on how it's spelled.
    private static let pieces = ["<unk>", "▁"] + "abcdefghijklmnopqrstuvwxyz0123456789'-.,".map(String.init)
    private static let syllables = ["ka", "lo", "mi", "ter", "san", "vel", "dor", "pi", "ree", "tun", "s", "gra"]
    private static let ordinary = ["the", "a", "in", "file", "we", "check", "co-op", "it's", ",", ".", "7", "is"]
    private var state: UInt64

    init(seed: UInt64) { state = (seed + 1) &* 0x9E37_79B9_7F4A_7C15 }

    struct Take {
        var timings: [TokenTiming]
        var sounds: [[Float]]
        var frame: Double
        var bias: Float
        var text: String { timings.map(\.token).joined() }
    }

    struct List {
        let terms: [String]
        let check: WordCheck
        let rescorer: VocabularyRescorer

        private func rescore(_ take: Take, _ timings: [TokenTiming]) -> VocabularyRescorer.RescoreOutput {
            rescorer.ctcTokenRescore(
                transcript: take.text, tokenTimings: timings, logProbs: take.sounds, frameDuration: take.frame,
                cbw: take.bias, marginSeconds: check.session.thresholds.marginSeconds,
                minSimilarity: ParakeetSpeech.similarity)
        }

        func whole(_ take: Take) -> String? {
            let result = rescore(take, take.timings)
            return result.wasModified ? result.text : nil
        }

        func near(_ take: Take) async -> String? {
            await check.corrected(text: take.text, tokenTimings: take.timings) { rescore(take, $0) }
        }
    }

    // MARK: - Making it up

    private mutating func below(_ limit: Int) -> Int {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Int((state >> 11) % UInt64(limit))
    }

    private mutating func any<T>(_ from: [T]) -> T { from[below(from.count)] }

    private mutating func word() -> String { (0...(1 + below(3))).map { _ in any(Self.syllables) }.joined() }

    /// Names that share words, so one is often part of another.
    mutating func list(_ given: [String]? = nil) async throws -> List {
        let pool = (0..<8).map { _ in word() }
        let count = any([11, 12, 14, 30])
        // The longest name sets how far around a match FluidAudio reads.
        let longest = any([2, 2, 3, 5])
        let terms =
            given
            ?? (0..<count).map { _ in
                let parts = (0..<min(longest, any([1, 1, 2, 2, 3, 4, 5]))).map { _ in below(3) == 0 ? word() : any(pool)
                }
                // A lone hyphen is what lets a hyphenated word elsewhere matter.
                return parts.joined(separator: below(8) == 0 ? " -- " : " ")
            }
        let folder = FileManager.default.temporaryDirectory.appending(path: "word-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ids = Dictionary(uniqueKeysWithValues: Self.pieces.enumerated().map { ($1, $0) })
        let tokenizer: [String: Any] = ["model": ["type": "BPE", "vocab": ids, "merges": [String]()]]
        try JSONSerialization.data(withJSONObject: tokenizer).write(to: folder.appending(path: "tokenizer.json"))
        let models = CtcModels(
            melSpectrogram: MLModel(), encoder: MLModel(), configuration: MLModelConfiguration(),
            vocabulary: Dictionary(uniqueKeysWithValues: Self.pieces.enumerated().map { ($0, $1) }), directory: folder)
        let session = try await VocabularyBoostingSession(
            vocabulary: CustomVocabularyContext(terms: terms.map { CustomVocabularyTerm(text: $0) }),
            ctcModels: models, thresholds: ParakeetSpeech.thresholds)
        let rescorer = try await VocabularyRescorer.create(
            spotter: CtcKeywordSpotter(models: models, blankId: Self.pieces.count), vocabulary: session.vocabulary,
            ctcModelDirectory: folder)
        return List(
            terms: terms, check: WordCheck(session: session, similarity: ParakeetSpeech.similarity), rescorer: rescorer)
    }

    private struct Word {
        var text: String
        /// What the sounds say from here on.
        var said: String
        /// In steps of the decoder's clock. Zero is common: words of no length, or starting together.
        var length: Int
        var pause: Int
        /// How far the clock goes back first.
        var back = 0
    }

    private mutating func nearly(_ term: String, edits: Int) -> String {
        var heard = Array(term)
        for _ in 0..<edits where heard.count > 1 {
            let place = below(heard.count)
            switch below(4) {
            case 0: heard.remove(at: place)
            case 1: heard.insert(any([" ", "-", "a"]), at: place)
            default: heard[place] = any(Array("aeiostrlmk"))
            }
        }
        return String(heard)
    }

    private mutating func words(_ heard: String, saying said: String, lengths: [Int], pauses: [Int]) -> [Word] {
        heard.split(separator: " ").enumerated().map { index, text in
            Word(text: String(text), said: index == 0 ? said : "", length: any(lengths), pause: any(pauses))
        }
    }

    private mutating func filler(_ count: Int, lengths: [Int], pauses: [Int], silent: Bool = false) -> [Word] {
        (0..<count).flatMap { _ in
            let word = any(Self.ordinary)
            return words(word, saying: silent ? "" : word, lengths: lengths, pauses: pauses)
        }
    }

    /// A near miss with a name FluidAudio already recognizes many words away, but only just before
    /// or after it in time: the name's sounds must not be used twice.
    private mutating func crowd(_ term: String) -> [Word] {
        let parts = term.split(separator: " ").map(String.init)
        let part = below(3) == 0 ? (below(2) == 0 ? parts[0] : parts[parts.count - 1]) : term
        var name = words(part, saying: term, lengths: [0, 1, 2, 4, 6], pauses: [0])
        var between = filler(below(9), lengths: [0, 0, 0, 1], pauses: [0], silent: true)
        var miss = words(nearly(term, edits: 1 + below(2)), saying: "", lengths: [0, 1, 2, 3], pauses: [0])
        if below(6) == 0 {
            // A clock that goes back: far apart in the text, at nearly the same moment.
            between = filler(12, lengths: [2, 4], pauses: [0], silent: true)
            let back = between.map(\.length).reduce(0, +)
            if below(2) == 0 {
                miss[0].back = back
                return name + between + miss
            }
            name[0].back = back
            return miss + between + name
        }
        return below(2) == 0 ? name + between + miss : miss + between + name
    }

    /// A term with a lone hyphen, which nobody says. FluidAudio only finds it as fewer words when
    /// some other word has a hyphen, here far away.
    private mutating func unsaidHyphen(_ term: String) -> [Word] {
        let lengths = [1, 2, 4]
        let far = filler(10, lengths: lengths, pauses: [0, 1])
        let heard = term.replacingOccurrences(of: " -- ", with: " ")
        return words("co-op", saying: "", lengths: lengths, pauses: [0]) + far
            + words(heard, saying: below(2) == 0 ? term : "", lengths: lengths, pauses: [0])
    }

    /// Listed terms said right, nearly right, twice, run together, crowded, first and last, among
    /// ordinary words.
    mutating func take(_ list: List) -> Take {
        let lengths = [0, 1, 2, 3, 4, 6]
        let pauses = [0, 0, 0, 1, 2, 6, 14]
        var spoken: [Word] = []
        for _ in 0..<(1 + below(3)) {
            spoken += filler(any([0, 0, 1, 3, 8]), lengths: lengths, pauses: pauses)
            let term = any(list.terms)
            if below(2) == 0 {
                spoken += crowd(term)
                continue
            }
            if term.contains(" -- "), below(2) == 0 {
                spoken += unsaidHyphen(term)
                continue
            }
            let heard = nearly(term, edits: below(4))
            let ending = any(["", "", "", "'s", "s'", ".", ",", "’s"])
            for _ in 0..<any([1, 1, 1, 2]) {
                spoken += words(
                    heard + ending, saying: below(3) == 0 ? heard : term, lengths: lengths, pauses: pauses)
            }
        }

        let step = 0.08
        let frame = any([step / 2, step])
        var timings: [TokenTiming] = []
        var starts: [Double] = []
        var time = Double(below(4)) * step
        for word in spoken {
            time = max(0, time - Double(word.back) * step)
            starts.append(time)
            let cut = word.text.index(word.text.startIndex, offsetBy: below(word.text.count + 1))
            for token in [any([" ", "▁"]) + word.text[..<cut], String(word.text[cut...])] where !token.isEmpty {
                timings.append(
                    TokenTiming(
                        token: token, tokenId: 0, startTime: time, endTime: time + Double(word.length) * step,
                        confidence: any([0.4, 0.8, 0.95, 0.99, 1])))
            }
            time += Double(word.length + word.pause) * step
        }

        // Noise, with the spoken letters louder where they were said.
        let blank = Self.pieces.count
        var loud = Array(repeating: blank, count: Int((timings.map(\.endTime).max() ?? 0) / frame) + 12)
        for (start, word) in zip(starts, spoken) where !word.said.isEmpty {
            for (offset, letter) in ("▁" + word.said.replacingOccurrences(of: " ", with: "▁")).enumerated() {
                let place = Int(start / frame) + offset + below(2)
                if place < loud.count { loud[place] = Self.pieces.firstIndex(of: String(letter)) ?? blank }
            }
        }
        let sounds = loud.map { loudest in
            (0...blank).map { $0 == loudest ? -Float(below(100)) / 100 : -3 - Float(below(900)) / 100 }
        }
        return Take(timings: timings, sounds: sounds, frame: frame, bias: any([0, 0, 1.5, 5]))
    }
}
