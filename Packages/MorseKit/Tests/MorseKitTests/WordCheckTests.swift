import CoreML
import FluidAudio
import Foundation
import Testing

@testable import MorseSpeech

/// Morse's quick word check against FluidAudio's own answer. A "no" where FluidAudio says "yes"
/// loses a correction; a "yes" where it says "no" runs the word checker for nothing.
@Suite struct WordCheckTests {
    @Test("Morse finds something to check exactly when FluidAudio does", arguments: 0..<24)
    func agrees(seed: Int) async throws {
        var random = Seeded(state: UInt64(seed + 1) &* 0x9E37_79B9_7F4A_7C15)
        // As Morse lists them for half the seeds: no aliases, and plain apostrophes.
        let terms = (0..<[1, 11, 30, 100][seed % 4]).map { _ in
            let term = Self.term(using: &random)
            return seed < 12
                ? term : CustomVocabularyTerm(text: term.text.replacingOccurrences(of: "’", with: "'"))
        }
        let check = try await Self.check(terms)
        for _ in 0..<60 {
            // Give timer-driven tests a turn between comparisons across the 24 parallel seeds.
            await Task.yield()
            let timings = Self.transcript(near: terms, using: &random)
            let text = timings.map(\.token).joined()
            let expected = check.session.hasCTCRescoringCandidates(text: text, tokenTimings: timings)
            #expect(
                check.hasCandidates(text: text, tokenTimings: timings) == expected,
                "\(timings.map(\.token)) with \(terms.map { [$0.text] + ($0.aliases ?? []) })")
        }
    }

    @Test(
        "Hard spellings get FluidAudio's answer",
        arguments: [
            // Heard, terms, FluidAudio's answer.
            ("the parapet speech actor", ["parakeet speech"], true),
            ("the parakeet speech actor", ["parakeet speech"], false),
            ("then git push it", ["git push", "git pull"], false),
            ("then git\u{2019} push it", ["git push", "git' push"], true),
            ("it\u{2019}s time", ["its time"], true),
            ("open the para keat file", ["parakeet"], true),
            ("a cafe\u{301} visit", ["café"], false),
            ("a cafe\u{301}s visit", ["cafés bar"], false),
            ("the cafè visit", ["café"], true),
            ("Quiltor\u{2019}s book", ["quilter"], true),
            ("quilter's book", ["quilter"], false),
            ("version 1234 is out", ["1235"], true),
            // A hyphenated word anywhere changes what FluidAudio tries everywhere.
            ("we saw one of the foobar bazqux", ["foobar -- bazqux"], false),
            ("a well-known one we saw of the foobar bazqux", ["foobar -- bazqux"], true),
            ("well-known things", ["well known thing"], true),
            ("a b c", ["a", "b"], false),
            ("", ["parakeet"], false),
            ("... , !", ["parakeet"], false),
        ])
    func hardSpellings(heard: String, terms: [String], expected: Bool) async throws {
        // Unlike anything heard, so there are too many terms for FluidAudio to always listen.
        let others = ["zzyzxqwv", "qqwwzzxx", "vvkkqqzz", "xxjjqqww", "wwzzkkjj", "jjxxvvqq"]
        let more = others.map { $0 + "aaa" }
        let check = try await Self.check((terms + others + more).map { CustomVocabularyTerm(text: $0) })
        let timings = heard.split(separator: " ").map { Self.timing(" " + $0) }
        #expect(check.session.hasCTCRescoringCandidates(text: heard, tokenTimings: timings) == expected)
        #expect(check.hasCandidates(text: heard, tokenTimings: timings) == expected)
    }

    @Test("With a few terms FluidAudio always listens, whatever was written")
    func fewTerms() async throws {
        let check = try await Self.check([CustomVocabularyTerm(text: "parakeet")])
        #expect(check.hasCandidates(text: "hello", tokenTimings: [Self.timing(" hello")]))
        #expect(!check.hasCandidates(text: "", tokenTimings: []))
    }

    @Test("A long dictation shows FluidAudio only the words around a near miss")
    func showsLittle() async throws {
        let check = try await Self.check(
            (0..<20).map { CustomVocabularyTerm(text: "zzyzx\($0)") } + [CustomVocabularyTerm(text: "parakeet speech")])
        var heard = Array(repeating: "ordinary", count: 2_000)
        #expect(check.starts(in: heard, settled: []).isEmpty)
        heard.replaceSubrange(1_000..<1_002, with: ["parapet", "speech"])
        let places = check.places(around: check.starts(in: heard, settled: []), in: heard)
        #expect(places.contains(integersIn: 1_000..<1_002))
        #expect(places.count < 20)
    }

    @Test("Text is normalized as FluidAudio does")
    func normalizes() {
        #expect(WordCheck.normalized("  It\u{2019}s,  Émile's\tco-op… №7! ") == "its émile's co-op 7")
        #expect(WordCheck.normalized("?! —") == "")
    }

    // MARK: - FluidAudio's session, without its models

    /// The check reads only text, so empty models and a one-token tokenizer are enough.
    private static func check(_ terms: [CustomVocabularyTerm]) async throws -> WordCheck {
        let folder = FileManager.default.temporaryDirectory.appending(path: "word-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try #"{"model": {"type": "BPE", "vocab": {"<unk>": 0}, "merges": []}}"#
            .write(to: folder.appending(path: "tokenizer.json"), atomically: true, encoding: .utf8)
        let models = CtcModels(
            melSpectrogram: MLModel(), encoder: MLModel(), configuration: MLModelConfiguration(), vocabulary: [:],
            directory: folder)
        let session = try await VocabularyBoostingSession(
            vocabulary: CustomVocabularyContext(terms: terms), ctcModels: models, thresholds: ParakeetSpeech.thresholds)
        return WordCheck(session: session, similarity: ParakeetSpeech.similarity)
    }

    // MARK: - Made-up words

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
    }

    private static let letters = Array("aaeeiioonrstlmkdpéßñœ7'’-ж한e\u{301}क्ष")
    private static let ordinary = [
        "the", "a", "in", "file", "we", "should", "check", "co-op", "it's", ",", "2027", "о",
    ]

    private static func word(_ lengths: ClosedRange<Int>, using random: inout Seeded) -> String {
        String((0..<Int.random(in: lengths, using: &random)).map { _ in letters.randomElement(using: &random)! })
    }

    /// One to six words, some of one letter, some empty, some with aliases.
    private static func term(using random: inout Seeded) -> CustomVocabularyTerm {
        func text() -> String {
            if Int.random(in: 0..<40, using: &random) == 0 {
                return ["", " ", "a", "é", "--", "foo -- bar"].randomElement(using: &random)!
            }
            let count = [1, 1, 1, 2, 2, 3, 4, 6].randomElement(using: &random)!
            return (0..<count).map { _ in
                Bool.random(using: &random) ? word(1...9, using: &random) : ordinary.randomElement(using: &random)!
            }.joined(separator: " ")
        }
        let aliases = Int.random(in: 0..<5, using: &random) == 0 ? [text(), text()] : nil
        return CustomVocabularyTerm(text: text(), aliases: aliases)
    }

    /// Ordinary words with up to two listed terms dropped in, each a few letters off, split into
    /// pieces the way a speech model writes them.
    private static func transcript(near terms: [CustomVocabularyTerm], using random: inout Seeded) -> [TokenTiming] {
        func filler() -> [String] {
            (0..<Int.random(in: 0...9, using: &random)).map { _ in ordinary.randomElement(using: &random)! }
        }
        var words = filler()
        for _ in 0..<Int.random(in: 0...2, using: &random) {
            let term = terms.randomElement(using: &random)!
            var heard = Array(([term.text] + (term.aliases ?? [])).randomElement(using: &random)!)
            for _ in 0..<Int.random(in: 0...3, using: &random) where !heard.isEmpty {
                let place = heard.indices.randomElement(using: &random)!
                switch Int.random(in: 0..<4, using: &random) {
                case 0: heard.remove(at: place)
                case 1: heard.insert(" ", at: place)
                case 2: heard[place] = heard[place].uppercased().first!
                default: heard[place] = letters.randomElement(using: &random)!
                }
            }
            words += String(heard).split(separator: " ").map(String.init)
            if Bool.random(using: &random), !words.isEmpty {
                words[words.count - 1] += ["'s", ".", ",", "’s"].randomElement(using: &random)!
            }
            words += filler()
        }
        return words.flatMap { word in
            let cut = word.index(word.startIndex, offsetBy: Int.random(in: 0...word.count, using: &random))
            let start = Bool.random(using: &random) ? " " : "▁"
            return [start + word[..<cut], String(word[cut...])].map(timing)
        }
    }

    private static func timing(_ token: String) -> TokenTiming {
        TokenTiming(token: token, tokenId: 1, startTime: 0, endTime: 0, confidence: 0.9)
    }
}
