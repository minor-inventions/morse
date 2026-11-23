import Foundation

/// How one clip went.
public struct ClipResult: Sendable, Equatable {
    public var id: String
    public var heard: String
    /// Code words the transcript got wrong.
    public var missing: [String]
    public var errors: WordErrors
    /// Time in the speech model.
    public var milliseconds: Int

    public init(id: String, heard: String, missing: [String], errors: WordErrors, milliseconds: Int) {
        self.id = id
        self.heard = heard
        self.missing = missing
        self.errors = errors
        self.milliseconds = milliseconds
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

    public var medianMilliseconds: Int {
        let sorted = clips.map(\.milliseconds).sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    public var worstMilliseconds: Int { clips.map(\.milliseconds).max() ?? 0 }

    public var summary: String {
        """
        Code words all right:  \(allCodeWordsRight)/\(prompts) prompts
        Word accuracy:         \(String(format: "%.1f", wordAccuracy * 100))%
        Transcription time:    median \(medianMilliseconds) ms, worst \(worstMilliseconds) ms per clip
        """
    }
}
