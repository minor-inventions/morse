import Foundation
import MorseCore

/// The chat with the assistant: what floats above the card when the pill is clicked, and the
/// earlier exchanges a follow-up carries. Both come from the assistant's entries in history
/// (`RecentDictations`), kept only on this Mac, so clearing history clears the chat.
public enum Chat {
    /// One bubble above the card.
    public struct Line: Equatable, Sendable, Identifiable {
        public enum Kind: Sendable { case day, you, morse, step }
        public let id: String
        public let kind: Kind
        public let text: String

        public init(id: String, kind: Kind, text: String) {
            self.id = id
            self.kind = kind
            self.text = text
        }
    }

    /// The most exchanges shown: older ones have faded out of the top by then.
    public static let shown = 12

    /// Oldest first: a day's label where the day changes, then each exchange's request, the
    /// steps taken and Morse's reply. `history` is newest first, as kept.
    public static func lines(
        history: [RecentDictations.Entry], now: Date = .now, calendar: Calendar = .current
    ) -> [Line] {
        var lines: [Line] = []
        var day: Date?
        for entry in history.filter(\.isAssistant).prefix(shown).reversed() {
            let start = calendar.startOfDay(for: entry.date)
            if start != day {
                day = start
                lines.append(Line(id: "day-\(entry.id)", kind: .day, text: label(start, now: now, calendar: calendar)))
            }
            lines.append(Line(id: "you-\(entry.id)", kind: .you, text: entry.text))
            for (index, step) in (entry.steps ?? []).enumerated() {
                lines.append(Line(id: "step-\(entry.id)-\(index)", kind: .step, text: step))
            }
            if let answer = entry.answer, !answer.isEmpty {
                lines.append(Line(id: "morse-\(entry.id)", kind: .morse, text: answer))
            }
        }
        return lines
    }

    static func label(_ day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(day, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    /// A request soon after another is a follow-up ("now send it"): within this long of the
    /// last one, the earlier requests and replies go with it.
    public static let followUpWindow: TimeInterval = 10 * 60
    /// The most earlier exchanges a follow-up carries.
    public static let followUpMost = 3

    /// What the planner gets for `request`: the request alone, or after the earlier requests
    /// Morse carried out in this conversation and its replies, as text. A conversation is
    /// requests each within `followUpWindow` of the next. Never steps or anything on screen.
    public static func task(_ request: String, history: [RecentDictations.Entry], now: Date = .now) -> String {
        var earlier: [RecentDictations.Entry] = []
        var after = now
        for entry in history where entry.steps != nil {
            guard after.timeIntervalSince(entry.date) <= followUpWindow, earlier.count < followUpMost else { break }
            earlier.append(entry)
            after = entry.date
        }
        guard !earlier.isEmpty else { return request }
        var lines = ["Earlier in this conversation, oldest first:"]
        for entry in earlier.reversed() {
            lines.append("- The user asked: \(entry.text)")
            if let answer = entry.answer, !answer.isEmpty { lines.append("  You replied: \(answer)") }
        }
        lines.append("Now the user asks: \(request)")
        return lines.joined(separator: "\n")
    }
}
