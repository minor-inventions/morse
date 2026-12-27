import Foundation
import MorseCalendar

/// Requests that change the calendar rather than ask about it.
extension CalendarQuestion {
    /// A request to add or move an event: "put the design review on Thursday at 3", "move my 3
    /// pm to Friday", "add lunch with Ari to my calendar". The planner writes the line.
    public static func changes(_ task: String) -> Bool {
        let lower = task.lowercased().replacingOccurrences(of: "’", with: "'")
        guard lower.count <= 200,
            lower.contains(Patterns.change)
        else { return false }
        let time = lower.contains(Patterns.time)
        return lower.contains(Patterns.event)
            || (time && CalendarDates().namesDay(in: lower))
            || lower.contains(Patterns.schedules)
                && CalendarDates().namesDay(in: lower)
    }

    /// "Undo that", said while Morse's last calendar change can still be taken back.
    public static func undoes(_ task: String) -> Bool {
        guard let at = CalendarDesk.undoable.withLock({ $0 }), Date().timeIntervalSince(at) < CalendarDesk.undoWindow
        else { return false }
        return undoPhrase(task)
    }

    /// "Undo that", "undo", "take it back", "Morse, remove that".
    static func undoPhrase(_ task: String) -> Bool {
        let phrase = task.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return phrase.wholeMatch(
            of:
                /(?:morse[,.:]?\s+)?(?:undo(?: that| it| the last (?:one|change|event))?|take (?:that|it) back|remove (?:that|it))[.!?]?/
        ) != nil
    }
}

/// Swift compiles a pattern written inline again on every call, which costs far more than matching it.
/// Kept here it compiles once. A `Regex` never changes, so threads can share it.
private enum Patterns {
    nonisolated(unsafe) static let change =
        /^(?:please\s+)?(?:can you\s+)?(?:add|put|move|schedule|book|reschedule)\b/
    nonisolated(unsafe) static let time = /\b(?:at|from)\s+\d|\b\d{1,2}(?::\d{2})?\s?(?:am|pm)\b|\bnoon\b/
    nonisolated(unsafe) static let event = /\b(?:calendar|meeting|appointment|event)\b/
    nonisolated(unsafe) static let schedules = /^(?:please\s+)?(?:schedule|reschedule|book)\b/
}
