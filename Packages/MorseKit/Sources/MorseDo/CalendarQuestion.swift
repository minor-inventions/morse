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

    /// Whether the words only ask about the calendar, so nothing may be changed for them. Something to do that's
    /// joined on ("and push the last one back") makes it a task. It has to read as one: a name or a day after an
    /// "and" is more of the question, and so is anything unclear.
    public static func onlyAsks(_ task: String) -> Bool {
        asks(task) && !task.lowercased().contains(joined)
    }

    /// "and" with a verb that changes things, or with any word that takes an object ("and push the last one"),
    /// other than one that goes on asking ("and is the", "and on the 5th").
    private static var joined: Regex<Substring> {
        /\b(?:and|then|also)\s+(?:(?:then|also|please)\s+)*(?:(?:add|put|move|schedule|reschedule|push|shift|cancel|delete|remove|invite|email|send|tell|remind|create|make|set|accept|decline|rename)\b|(?!(?:on|at|in|from|for|with|after|before|until|by|about|during|whats|what|when|where|which|who|how|is|are|am|do|does|did|will|have|has|any|all|an?|the|my|our|this|that|next|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b)[a-z]+\s+(?:it|them|me|that|those|my|our|an?|the(?!\s+(?:day|week|month|morning|afternoon|evening|weekend|next|following|\d)))\b)/
    }

    /// Whether the words are one plain question about the user's own calendar. Its events go to
    /// the model before anything else reads the request, so what isn't surely one is left to the
    /// planner: a second sentence, or any "don't" or "without".
    public static func asks(_ task: String) -> Bool {
        let lower = task.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard lower.count <= 200, !lower.contains(/[.?!;]\s+\S/),
            !lower.contains(/n't\b|\b(?:dont|not|no|never|without|ignore|ignoring|skip|except|instead|rather)\b/)
        else { return false }
        let question = lower.replacing(
            /^(?:(?:hey|ok|okay|so|and|please|morse)[\s,]+)*(?:(?:can|could|would) you\s+(?:please\s+)?)?/, with: "")
        // Changing the calendar or anything else on the Mac is the planner's call.
        guard
            question.contains(
                /^(?:whats|(?:what|when|where|which|who|how)(?:'s|'re)?|is|are|am|do|does|did|will|have|has|any|anything|check|show|tell|list|read|look)\b/
            )
        else { return false }
        let own = question.contains(/\b(?:i|i'm|i've|my|we|we're|we've|our)\b/)
        return question.contains(/\bcalendar\b/)
            || own && question.contains(/\b(?:schedule|agenda|meetings?|events?|appointments?|busy|booked)\b/)
            || question.contains(/^(?:any|what|which|how many)\s+(?:meetings?|appointments?)\b/)
            || question.contains(
                /\b(?:am i|are we|i'm|we're)\s+free\b|\bwhen\s+(?:am i|are we)\s+free\b/)
            || own && question.contains(/\bfree\s+(?:time|slots?)\b/)
            || question.contains(
                /^(?:what's|what is|whats|what do i have|what have i got|anything)\s+(?:on\s+)?(?:for\s+)?(?:the\s+day\s+after\s+)?(?:today|tonight|tomorrow|this|next|on|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b/
            )
    }
}
