import Foundation
import Testing

@testable import MorseEval

@Suite("Scoreboard summary")
struct SummaryTests {
    @Test func percentileIsNearestRank() {
        let twenty = Array(1...20)
        #expect(percentile(twenty, 0.5) == 10)
        #expect(percentile(twenty, 0.95) == 19)
        #expect(percentile(twenty, 1) == 20)
        #expect(percentile([7], 0.95) == 7)
        #expect(percentile([], 0.95) == 0)
        #expect(percentile([300, 100, 200], 0.5) == 200)
    }

    @Test func cleanupCountsOnlyWhatWasSent() {
        let clean = WordErrors(errors: 0, words: 10)
        let messy = WordErrors(errors: 2, words: 10)
        let results = [
            CleanupResult(id: "a", outcome: .skipped, before: clean, after: clean, milliseconds: nil),
            CleanupResult(id: "b", outcome: .cleaned, before: messy, after: clean, milliseconds: 600),
            CleanupResult(id: "c", outcome: .cleaned, before: messy, after: clean, milliseconds: 900),
            CleanupResult(id: "d", outcome: .changedMeaning, before: messy, after: messy, milliseconds: nil),
            CleanupResult(id: "e", outcome: .failed, before: messy, after: messy, milliseconds: nil),
        ]
        let summary = CleanupSummary(model: "test", results: results)
        #expect(summary.prompts == 5)
        #expect(summary.sent == 4)
        #expect(summary.cleaned == 2)
        #expect(summary.changedMeaning == 1)
        #expect(summary.failed == 1)
        #expect(summary.guardRate == 0.25)
        #expect(abs(summary.accuracyBefore - 0.8) < 0.0001)
        #expect(abs(summary.accuracyAfter - 0.9) < 0.0001)
        #expect(summary.medianMilliseconds == 600)
        #expect(summary.p95Milliseconds == 900)
    }

    @Test func evalSummaryRoundTrips() throws {
        let clip = ClipResult(
            id: "x", heard: "a b", missing: [], errors: WordErrors(errors: 1, words: 10), milliseconds: 80)
        let summary = EvalSummary(
            set: "synthetic", model: "Parakeet", report: Report(clips: [clip]), modelLoadMilliseconds: 900)
        #expect(abs(summary.wordErrorRate - 0.1) < 0.0001)
        #expect(summary.transcribeP95Milliseconds == 80)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("summary-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try summary.write(to: url)
        #expect(try JSONDecoder().decode(EvalSummary.self, from: Data(contentsOf: url)) == summary)
    }
}
