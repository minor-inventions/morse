import Foundation

/// How one clip went.
public struct ClipResult: Sendable, Equatable {
    public var id: String
    public var heard: String
    /// Code words the transcript got wrong.
    public var missing: [String]
    public var errors: WordErrors
    /// Time in the speech model, or nil if the clip never reached it.
    public var milliseconds: Int?
    /// How many times each rule changed the text.
    public var fired: [String: Int]
    /// Time in the rules stage.
    public var rulesMicroseconds: Int

    public init(
        id: String, heard: String, missing: [String], errors: WordErrors, milliseconds: Int?,
        fired: [String: Int] = [:], rulesMicroseconds: Int = 0
    ) {
        self.id = id
        self.heard = heard
        self.missing = missing
        self.errors = errors
        self.milliseconds = milliseconds
        self.fired = fired
        self.rulesMicroseconds = rulesMicroseconds
    }
}

/// The numbers `just eval` prints.
public struct Report: Sendable {
    public let clips: [ClipResult]

    public init(clips: [ClipResult]) {
        self.clips = clips
    }

    public var prompts: Int { clips.count }

    /// Prompts where every code word came out spelled right.
    public var allCodeWordsRight: Int { clips.filter(\.missing.isEmpty).count }

    /// 1 - (wrong, missing and extra words) / (expected words), across all clips.
    public var wordAccuracy: Double {
        let words = clips.map(\.errors.words).reduce(0, +)
        guard words > 0 else { return 0 }
        let errors = clips.map(\.errors.errors).reduce(0, +)
        return max(0, 1 - Double(errors) / Double(words))
    }

    /// Clips the pipeline skipped as silence. They count as misses, not in the timing.
    public var skipped: Int { clips.filter { $0.milliseconds == nil }.count }

    public var medianMilliseconds: Int {
        let sorted = clips.compactMap(\.milliseconds).sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    public var worstMilliseconds: Int { clips.compactMap(\.milliseconds).max() ?? 0 }

    /// How many times each rule fired, across all clips.
    public var fired: [String: Int] {
        clips.reduce(into: [:]) { total, clip in total.merge(clip.fired, uniquingKeysWith: +) }
    }

    /// "flags 6, ports 2", most first, or "none".
    public var firedSummary: String {
        let counts = fired.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        return counts.isEmpty ? "none" : counts.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
    }

    public var worstRulesMicroseconds: Int { clips.map(\.rulesMicroseconds).max() ?? 0 }

    public var summary: String {
        """
        Code words all right:  \(allCodeWordsRight)/\(prompts) prompts
        Word accuracy:         \(String(format: "%.1f", wordAccuracy * 100))%
        Transcription time:    median \(medianMilliseconds) ms, worst \(worstMilliseconds) ms per clip
        Rules fired:           \(firedSummary) (worst \(worstRulesMicroseconds) µs per clip)
        """ + (skipped > 0 ? "\nNever reached the model: \(skipped) clips (too quiet or too short)" : "")
    }
}
