import Foundation

/// Late at night by the Mac's own clock and time zone, from 23:00 up to 05:00: the idle Morse in
/// the notch's tab has a lid over the top of each eye and moves a little slower (`IdleMorse.Tuning.Late`). Like
/// `SpecialDay`, only the face knows about it, and nothing extra moves.
public enum LateHours {
    /// The hours start at `starts`:00 and end at `ends`:00, local time.
    public static let starts = 23, ends = 5

    /// Whether `date` falls in the late hours, in `calendar`'s time zone.
    public static func covers(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= starts || hour < ends
    }

    /// The first moment after `date` when the late hours start or end: the one time to look again.
    public static func next(after date: Date, calendar: Calendar = .current) -> Date {
        let hour = covers(date, calendar: calendar) ? ends : starts
        // `.nextTime`: a day whose clock skips that hour still switches at the first moment after.
        return calendar.nextDate(
            after: date, matching: DateComponents(hour: hour, minute: 0, second: 0), matchingPolicy: .nextTime)
            ?? date.addingTimeInterval(3600)
    }
}
