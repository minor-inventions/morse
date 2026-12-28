import Foundation
import MorseCalendar

/// A spoken question about the calendar, read on the Mac: "what's on tomorrow?", "when am I
/// free Thursday?". The run looks the days up before its first planner call, so the answer
/// takes one call. Anything else is left to the planner, which can still write `calendar find`.
public enum CalendarQuestion {
    /// The `calendar find` line for the question, or nil.
    public static func line(_ task: String, dates: CalendarDates = CalendarDates()) -> String? {
        guard asks(task), let range = dates.range(in: task) else { return nil }
        let calendar = dates.calendar
        let first = CalendarDesk.format("yyyy-MM-dd", range.start, calendar)
        let lastDay = calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.start
        let last = CalendarDesk.format("yyyy-MM-dd", lastDay, calendar)
        var line = "calendar find " + (first == last ? first : first + " " + last)
        let lower = task.lowercased()
        if lower.contains(/\bwhere\b/) { line += " where" }
        // "My agenda" is the day's schedule; only one meeting's agenda is in its notes.
        if lower.contains(
            /\bnotes?\b|\bagenda (?:for|of|in) (?:my|the|our|that) .*\b(?:meeting|review|sync|call|standup|appointment)\b|\b(?:meeting|review|sync|call|standup|appointment)(?:['’]s)? agenda\b/
        ) {
            line += " notes"
        }
        return line
    }

    /// Whether the words only ask about the calendar, so nothing may be changed for them. A verb that changes
    /// something, joined on with what it changes ("and push the last one back"), makes it a task. Anything else
    /// stays a question: a change it did ask for is then refused, which is better than one it didn't.
    public static func onlyAsks(_ task: String) -> Bool {
        asks(task)
            && !task.lowercased().contains(
                /\b(?:and|then|also)\s+(?:(?:then|also|please)\s+)*(?:add|put|move|schedule|reschedule|push|shift|nudge|bump|change|cancel|delete|remove|invite|email|message|send|tell|remind|create|make|set|accept|decline|rename)\s+(?!(?:on|at|in|for|from|with|before|after|until|by|and|or|then|today|tonight|tomorrow)\b)\w/
            )
    }

    /// Whether the words are one plain question about the user's own calendar. Its events go to
    /// the model before anything else reads the request, so what isn't surely one is left to the
    /// planner: a second sentence, or any "don't" or "without".
    public static func asks(_ task: String) -> Bool {
        let lower = task.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard lower.count <= 200, !lower.contains(Patterns.secondSentence),
            !lower.contains(Patterns.negated)
        else { return false }
        let question = lower.replacing(Patterns.address, with: "")
        // Changing the calendar or anything else on the Mac is the planner's call.
        guard
            question.contains(Patterns.question)
        else { return false }
        let own = question.contains(Patterns.own)
        return question.contains(Patterns.calendar)
            || own && question.contains(Patterns.event)
            || question.contains(Patterns.anyMeetings)
            || question.contains(Patterns.free)
            || own && question.contains(Patterns.freeTime)
            || question.contains(Patterns.agenda)
    }
}

/// Swift compiles a pattern written inline again on every call, which costs far more than matching it.
/// Kept here it compiles once. A `Regex` never changes, so threads can share it.
private enum Patterns {
    nonisolated(unsafe) static let secondSentence = /[.?!;]\s+\S/
    nonisolated(unsafe) static let negated =
        /n't\b|\b(?:dont|not|no|never|without|ignore|ignoring|skip|except|instead|rather)\b/
    nonisolated(unsafe) static let address =
        /^(?:(?:hey|ok|okay|so|and|please|morse)[\s,]+)*(?:(?:can|could|would) you\s+(?:please\s+)?)?/
    nonisolated(unsafe) static let question =
        /^(?:whats|(?:what|when|where|which|who|how)(?:'s|'re)?|is|are|am|do|does|did|will|have|has|any|anything|check|show|tell|list|read|look)\b/
    nonisolated(unsafe) static let own = /\b(?:i|i'm|i've|my|we|we're|we've|our)\b/
    nonisolated(unsafe) static let calendar = /\bcalendar\b/
    nonisolated(unsafe) static let event = /\b(?:schedule|agenda|meetings?|events?|appointments?|busy|booked)\b/
    nonisolated(unsafe) static let anyMeetings = /^(?:any|what|which|how many)\s+(?:meetings?|appointments?)\b/
    nonisolated(unsafe) static let free = /\b(?:am i|are we|i'm|we're)\s+free\b|\bwhen\s+(?:am i|are we)\s+free\b/
    nonisolated(unsafe) static let freeTime = /\bfree\s+(?:time|slots?)\b/
    nonisolated(unsafe) static let agenda =
        /^(?:what's|what is|whats|what do i have|what have i got|anything)\s+(?:on\s+)?(?:for\s+)?(?:the\s+day\s+after\s+)?(?:today|tonight|tomorrow|this|next|on|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b/
}
