import Foundation

/// A day Morse dresses up for, by the Mac's own calendar and time zone. Only the face
/// changes, and only while it's that day; nothing else knows about it. A new one is a case here
/// and a rule in `covers`.
public enum SpecialDay: String, CaseIterable, Equatable, Sendable {
    /// January 1, all day: a party hat.
    case newYear

    /// The special day `date` falls on, if any, in `calendar`'s time zone.
    public static func on(_ date: Date, calendar: Calendar = .current) -> SpecialDay? {
        let day = calendar.dateComponents([.month, .day], from: date)
        return allCases.first { $0.covers(month: day.month, day: day.day) }
    }

    private func covers(month: Int?, day: Int?) -> Bool {
        switch self {
        case .newYear: month == 1 && day == 1
        }
    }
}
