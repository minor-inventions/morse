import Foundation

/// Duration controls the camera move, never advancement to another step.
public struct VisualShot: Sendable, Equatable {
    public let index: Int
    public let duration: Double
    public let start: Date

    public init(index: Int, line: String, start: Date = .now) {
        self.index = index
        self.start = start
        let words = line.split(whereSeparator: \.isWhitespace).count
        duration = min(12, max(3, Double(words) / 2.6 + 0.55, Double(line.count) / 16))
    }
}

/// The validated narration is the lesson plan. Indices stay tied to the original
/// scene even when hidden parts are omitted. Interruptions replay one whole step.
public struct VisualLesson: Sendable {
    public enum Command: Sendable {
        case pause, resume, restart, next, previous

        public static func parse(_ request: String, active: Bool) -> Self? {
            var text = request.lowercased().trimmingCharacters(
                in: .whitespacesAndNewlines.union(.punctuationCharacters))
            for prefix in ["can you ", "could you ", "please "] where text.hasPrefix(prefix) {
                text.removeFirst(prefix.count)
            }
            switch text {
            case "teach me how this works", "teach me how it works", "start a lesson", "start the lesson",
                "restart the lesson", "restart the tour", "walk me through this step by step":
                return .restart
            default: break
            }
            guard active else { return nil }
            switch text {
            case "pause", "wait", "hold on", "pause the tour", "pause the lesson", "pause the walkthrough":
                return .pause
            case "resume", "go on", "continue", "keep going", "resume the lesson", "resume the walkthrough",
                "resume the tour", "pick up where we left off", "repeat that step", "repeat this step":
                return .resume
            case "skip this step", "skip ahead", "next step": return .next
            case "previous step", "go back one step": return .previous
            default: return nil
            }
        }
    }

    public let revision: UUID
    public let lines: [String]
    public private(set) var index = 0

    public init(revision: UUID, lines: [String], selected: Int? = nil) {
        self.revision = revision
        self.lines = lines
        if let selected, lines.indices.contains(selected) { index = selected }
    }

    public func visibleSteps(hidden: Set<Int>) -> [Int] {
        lines.indices.filter { !hidden.contains($0) }
    }

    public mutating func seek(_ command: Command, hidden: Set<Int>) -> Bool {
        let visible = visibleSteps(hidden: hidden)
        let destination: Int?
        switch command {
        case .restart: destination = visible.first
        case .previous: destination = visible.last { $0 < index } ?? visible.first
        case .next: destination = visible.first { $0 > index }
        case .resume, .pause: destination = visible.first { $0 >= index }
        }
        guard let destination else { return false }
        index = destination
        return true
    }
}
