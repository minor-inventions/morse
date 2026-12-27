import Foundation
import Testing

@testable import MorseShell

@Suite("Days Morse dresses up for")
struct SpecialDayTests {
    func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    func date(_ text: String, in calendar: Calendar) -> Date {
        let parts = text.split(whereSeparator: { "-T:".contains($0) }).map { Int($0)! }
        return calendar.date(
            from: DateComponents(
                year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4],
                second: parts.count > 5 ? parts[5] : 0))!
    }

    @Test("New Year is all of January 1, from midnight to 23:59:59")
    func newYearAllDay() {
        let local = calendar("America/Los_Angeles")
        #expect(SpecialDay.on(date("2026-12-31T23:59:59", in: local), calendar: local) == nil)
        #expect(SpecialDay.on(date("2027-01-01T00:00", in: local), calendar: local) == .newYear)
        #expect(SpecialDay.on(date("2027-01-01T12:00", in: local), calendar: local) == .newYear)
        #expect(SpecialDay.on(date("2027-01-01T23:59:59", in: local), calendar: local) == .newYear)
        #expect(SpecialDay.on(date("2027-01-02T00:00", in: local), calendar: local) == nil)
    }

    @Test("Every other day is ordinary")
    func ordinaryDays() {
        let local = calendar("Europe/London")
        var day = date("2027-01-02T09:00", in: local)
        for _ in 0..<364 {
            #expect(SpecialDay.on(day, calendar: local) == nil)
            day = local.date(byAdding: .day, value: 1, to: day)!
        }
        #expect(SpecialDay.on(day, calendar: local) == .newYear)
    }

    @Test("It follows the Mac's own time zone, not UTC")
    func localTime() {
        let tokyo = calendar("Asia/Tokyo"), newYork = calendar("America/New_York")
        // 09:00 on January 1 in Tokyo is still December 31 in New York.
        let moment = date("2027-01-01T09:00", in: tokyo)
        #expect(SpecialDay.on(moment, calendar: tokyo) == .newYear)
        #expect(SpecialDay.on(moment, calendar: newYork) == nil)
    }
}
