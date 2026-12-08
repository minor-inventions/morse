import Foundation

/// The value at `fraction` (0.5 median, 0.95 p95) of `values`, nearest rank: the
/// smallest value with at least that share of the values at or below it. 0 when empty.
public func percentile(_ values: [Int], _ fraction: Double) -> Int {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    let rank = Int((fraction * Double(sorted.count)).rounded(.up))
    return sorted[min(max(rank, 1), sorted.count) - 1]
}

/// What happened to one prompt sent through cleanup, by name only.
public enum CleanupOutcome: String, Sendable, Codable, Equatable {
    /// The model's reply was pasted.
    case cleaned
    /// The gate found nothing to clean, so nothing was sent.
    case skipped
    /// The reply changed a number or a "not" (`MeaningGuard`), so the plain text was pasted.
    case changedMeaning
    /// The reply was empty or added words, so the plain text was pasted.
    case unusable
    /// No reply in time, or an error from the provider.
    case failed
}

/// One prompt from a `--cleanup` run: the transcript before and after cleanup,
/// each scored against the prompt's expected (clean) text.
public struct CleanupResult: Sendable, Equatable {
    public var id: String
    public var outcome: CleanupOutcome
    public var before: WordErrors
    public var after: WordErrors
    /// Time in the cleanup model, when a reply was pasted.
    public var milliseconds: Int?

    public init(id: String, outcome: CleanupOutcome, before: WordErrors, after: WordErrors, milliseconds: Int?) {
        self.id = id
        self.outcome = outcome
        self.before = before
        self.after = after
        self.milliseconds = milliseconds
    }
}

/// The cleanup numbers on the scoreboard.
public struct CleanupSummary: Sendable, Codable, Equatable {
    public var model: String
    public var prompts: Int
    /// Prompts that went to the model (the gate didn't skip them).
    public var sent: Int
    public var cleaned: Int
    /// Replies `MeaningGuard` threw away.
    public var changedMeaning: Int
    public var unusable: Int
    public var failed: Int
    /// Word accuracy against the clean target, on the prompts sent, before and after cleanup.
    public var accuracyBefore: Double
    public var accuracyAfter: Double
    public var medianMilliseconds: Int
    public var p95Milliseconds: Int

    /// Share of sent prompts whose reply `MeaningGuard` rejected.
    public var guardRate: Double { sent == 0 ? 0 : Double(changedMeaning) / Double(sent) }

    public init(model: String, results: [CleanupResult]) {
        let sent = results.filter { $0.outcome != .skipped }
        self.model = model
        prompts = results.count
        self.sent = sent.count
        cleaned = sent.filter { $0.outcome == .cleaned }.count
        changedMeaning = sent.filter { $0.outcome == .changedMeaning }.count
        unusable = sent.filter { $0.outcome == .unusable }.count
        failed = sent.filter { $0.outcome == .failed }.count
        accuracyBefore = accuracy(sent.map(\.before))
        accuracyAfter = accuracy(sent.map(\.after))
        let times = sent.compactMap(\.milliseconds)
        medianMilliseconds = percentile(times, 0.5)
        p95Milliseconds = percentile(times, 0.95)
    }

    public var text: String {
        """
        Cleanup (\(model)):  sent \(sent) of \(prompts); pasted the reply \(cleaned), \
        meaning guard threw out \(changedMeaning) (\(String(format: "%.0f", guardRate * 100))%), \
        unusable \(unusable), failed \(failed)
        Against the clean text: \(String(format: "%.1f", accuracyBefore * 100))% before cleanup, \
        \(String(format: "%.1f", accuracyAfter * 100))% after
        Cleanup time:          median \(medianMilliseconds) ms, p95 \(p95Milliseconds) ms
        """
    }
}

/// 1 - errors / words, across `scores`.
func accuracy(_ scores: [WordErrors]) -> Double {
    let words = scores.map(\.words).reduce(0, +)
    guard words > 0 else { return 0 }
    return max(0, 1 - Double(scores.map(\.errors).reduce(0, +)) / Double(words))
}

/// What `just eval --json <file>` writes, for `just scoreboard`.
public struct EvalSummary: Sendable, Codable, Equatable {
    public var set: String
    public var model: String
    public var prompts: Int
    public var codeWordsRight: Int
    public var wordAccuracy: Double
    /// Word error rate: 1 - word accuracy.
    public var wordErrorRate: Double
    /// The same, on the words outside code words only.
    public var plainWordErrorRate: Double
    /// Missed code words heard right but written wrong, and misheard.
    public var codeWordsWrittenWrong: Int
    public var codeWordsMisheard: Int
    public var transcribeMedianMilliseconds: Int
    public var transcribeP95Milliseconds: Int
    /// Loading the speech model from files already on the Mac.
    public var modelLoadMilliseconds: Int
    /// For a set with cleanup labels: messy prompts the gate skipped although they were still messy as heard.
    public var gateMissed: Int?
    public var cleanup: CleanupSummary?

    public init(
        set: String, model: String, report: Report, modelLoadMilliseconds: Int, gateMissed: Int? = nil,
        cleanup: CleanupSummary? = nil
    ) {
        self.set = set
        self.model = model
        prompts = report.prompts
        codeWordsRight = report.allCodeWordsRight
        wordAccuracy = report.wordAccuracy
        wordErrorRate = 1 - report.wordAccuracy
        plainWordErrorRate = 1 - report.plainWordAccuracy
        codeWordsWrittenWrong = report.codeWordsWrittenWrong
        codeWordsMisheard = report.codeWordsMisheard
        let times = report.clips.compactMap(\.milliseconds)
        transcribeMedianMilliseconds = percentile(times, 0.5)
        transcribeP95Milliseconds = percentile(times, 0.95)
        self.modelLoadMilliseconds = modelLoadMilliseconds
        self.gateMissed = gateMissed
        self.cleanup = cleanup
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url)
    }
}
