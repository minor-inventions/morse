import Foundation
import Testing

@testable import MorseCalendar

/// Days and times as people say them, read in the Mac's time zone.
struct CalendarDatesTests {
    static func dates(_ zone: String = "Europe/London", now: String = "2026-12-22T14:05:00") -> CalendarDates {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = 2
        return CalendarDates(now: date(now, zone), calendar: calendar)
    }

    static func date(_ local: String, _ zone: String = "Europe/London") -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: zone)!
        formatter.dateFormat = local.count == 10 ? "yyyy-MM-dd" : "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: local)!
    }

    // 2026-12-22 is a Tuesday.

    @Test func tomorrowIsTheNextWholeDay() {
        let range = Self.dates().range("tomorrow")
        #expect(range == DateInterval(start: Self.date("2026-12-23"), end: Self.date("2026-12-24")))
    }

    @Test func aWeekdayIsTheComingOne() {
        #expect(Self.dates().day("thursday") == Self.date("2026-12-24"))
        #expect(Self.dates().day("Thu") == Self.date("2026-12-24"))
        // Today's weekday is today; "next" moves it a week.
        #expect(Self.dates().day("tuesday") == Self.date("2026-12-22"))
        #expect(Self.dates().day("next tuesday") == Self.date("2026-12-29"))
        #expect(Self.dates().day("monday") == Self.date("2026-12-28"))
    }

    @Test func thursdayAtThreeIsTheAfternoon() {
        let start = Self.dates().start("Thursday at 3")
        #expect(start == CalendarDates.Start(date: Self.date("2026-12-24T15:00:00"), timed: true))
        #expect(Self.dates().start("thursday 3pm")?.date == Self.date("2026-12-24T15:00:00"))
        #expect(Self.dates().start("3:30 pm on thursday")?.date == Self.date("2026-12-24T15:30:00"))
        #expect(Self.dates().start("thursday at 9")?.date == Self.date("2026-12-24T09:00:00"))
        #expect(Self.dates().start("thursday at 9pm")?.date == Self.date("2026-12-24T21:00:00"))
        #expect(Self.dates().start("thursday at noon")?.date == Self.date("2026-12-24T12:00:00"))
        #expect(Self.dates().start("thursday 15:00")?.date == Self.date("2026-12-24T15:00:00"))
        #expect(Self.dates().start("tomorrow 9:30am")?.date == Self.date("2026-12-23T09:30:00"))
    }

    @Test func theStampThePlannerWrites() {
        #expect(Self.dates().start("2026-12-24T15:00")?.date == Self.date("2026-12-24T15:00:00"))
        #expect(Self.dates().start("2026-12-24 15:00")?.date == Self.date("2026-12-24T15:00:00"))
    }

    @Test func aTimeAloneThatHasPassedIsTomorrows() {
        #expect(Self.dates().start("at 3")?.date == Self.date("2026-12-22T15:00:00"))
        #expect(Self.dates().start("at 9")?.date == Self.date("2026-12-23T09:00:00"))
    }

    @Test func aDayAloneIsAllDay() {
        #expect(Self.dates().start("friday") == CalendarDates.Start(date: Self.date("2026-12-25"), timed: false))
        #expect(Self.dates().start("2026-12-25")?.timed == false)
    }

    @Test func unreadableIsNil() {
        #expect(Self.dates().start("sometime soon") == nil)
        #expect(Self.dates().start("thursday at 25") == nil)
        #expect(Self.dates().start("thursday at 3:75") == nil)
        #expect(Self.dates().range("blue") == nil)
        #expect(Self.dates().day("2026-13-01") == nil)
        #expect(Self.dates().day("february 30") == nil)
    }

    @Test func monthsAndDays() {
        #expect(Self.dates().day("december 24") == Self.date("2026-12-24"))
        #expect(Self.dates().day("24th dec") == Self.date("2026-12-24"))
        // Past this year: next year's.
        #expect(Self.dates().day("jan 3") == Self.date("2027-01-03"))
        #expect(Self.dates().day("march 3 2027") == Self.date("2027-03-03"))
    }

    @Test func rangesOfDays() {
        let dates = Self.dates()
        #expect(
            dates.range("2026-12-24 2026-12-26")
                == DateInterval(start: Self.date("2026-12-24"), end: Self.date("2026-12-27")))
        #expect(
            dates.range("thursday to saturday")
                == DateInterval(start: Self.date("2026-12-24"), end: Self.date("2026-12-27")))
        // The week runs Monday to Sunday; this week starts today.
        #expect(dates.range("this week") == DateInterval(start: Self.date("2026-12-22"), end: Self.date("2026-12-28")))
        #expect(dates.range("next week") == DateInterval(start: Self.date("2026-12-28"), end: Self.date("2027-01-04")))
        #expect(
            dates.range("this weekend") == DateInterval(start: Self.date("2026-12-26"), end: Self.date("2026-12-28")))
    }

    @Test func aRangeInASentence() {
        let dates = Self.dates()
        #expect(dates.range(in: "What's on tomorrow?") == dates.range("tomorrow"))
        #expect(dates.range(in: "When am I free Thursday?") == dates.range("thursday"))
        #expect(dates.range(in: "any meetings next week") == dates.range("next week"))
        #expect(dates.range(in: "what's the weather like") == nil)
    }

    @Test func theDayAfterTomorrowIsItsOwnDay() {
        let dates = Self.dates()
        #expect(dates.range(in: "What's on my calendar the day after tomorrow?") == dates.range("2026-12-24"))
        #expect(
            dates.day("the day after tomorrow") == nil && dates.day("day after tomorrow") == Self.date("2026-12-24"))
        #expect(dates.day("day before yesterday") == Self.date("2026-12-20"))
        #expect(dates.day("day after thursday") == nil)
    }

    @Test(arguments: [
        "what's on the day after thursday", "what's on a week from thursday", "what's on thursday or friday",
        "any meetings after tomorrow", "am I free every thursday", "what did I have last thursday",
        "what's on next week thursday", "am I free two weeks from tomorrow",
    ])
    func aDayOtherWordsCouldMoveIsNotGuessed(_ sentence: String) {
        #expect(Self.dates().range(in: sentence) == nil)
    }

    @Test func eachTimeZoneReadsItsOwnClock() {
        let tokyo = Self.dates("Asia/Tokyo", now: "2026-12-22T14:05:00")
        let angeles = Self.dates("America/Los_Angeles", now: "2026-12-22T14:05:00")
        #expect(tokyo.start("thursday at 3")?.date == Self.date("2026-12-24T15:00:00", "Asia/Tokyo"))
        #expect(angeles.start("thursday at 3")?.date == Self.date("2026-12-24T15:00:00", "America/Los_Angeles"))
        // The same words, a different moment: 3 pm in Tokyo is 10 pm the night before in Los Angeles.
        #expect(tokyo.start("thursday at 3")?.date != angeles.start("thursday at 3")?.date)
    }

    @Test func aDayAcrossTheClockChangeIsWhole() {
        // Clocks in Los Angeles go forward on Sunday 8 March 2026: that day has 23 hours.
        let dates = Self.dates("America/Los_Angeles", now: "2026-03-07T10:00:00")
        let sunday = dates.range("tomorrow")
        #expect(sunday?.duration == TimeInterval(23 * 3600))
        #expect(dates.start("tomorrow at 3")?.date == Self.date("2026-03-08T15:00:00", "America/Los_Angeles"))
    }

    @Test func lengths() {
        #expect(CalendarDates.length("30m") == .minutes(30))
        #expect(CalendarDates.length("45min") == .minutes(45))
        #expect(CalendarDates.length("1h") == .minutes(60))
        #expect(CalendarDates.length("1h30m") == .minutes(90))
        #expect(CalendarDates.length("1h30") == .minutes(90))
        #expect(CalendarDates.length("1.5h") == .minutes(90))
        #expect(CalendarDates.length("2 hours") == .minutes(120))
        #expect(CalendarDates.length("90 minutes") == .minutes(90))
        #expect(CalendarDates.length("allday") == .allDay)
        #expect(CalendarDates.length("all-day") == .allDay)
        #expect(CalendarDates.length("0m") == nil)
        #expect(CalendarDates.length("forever") == nil)
    }
}

extension CalendarDatesTests {
    @Test func auditInvalidCalendarValues() {
        let dates = Self.dates()
        #expect(dates.start("2027-02-30T10:00") == nil)
        #expect(dates.day("2027-02-29") == nil)
        #expect(dates.day("2028-02-29") != nil)
        #expect(CalendarDates.length("0.0h") == nil)
        #expect(CalendarDates.length("25.5h") == nil)
    }
}

extension CalendarDatesTests {
    @Test func exactDaysAndClockTimes() {
        let dates = Self.dates("America/Los_Angeles", now: "2026-03-07T10:00:00")
        #expect(dates.range("2026-04-31") == nil)
        #expect(dates.start("2026-03-08T02:30") == nil)
        #expect(dates.start("tomorrow at 2:30am") == nil)
        #expect(dates.start("2028-02-29T10:00")?.date == Self.date("2028-02-29T10:00:00", "America/Los_Angeles"))
    }

    @Test func durationLimitsApplyToEverySpelling() {
        for invalid in ["0m", "0h", "0.0h", "1h60m", "24h1m", "24.1h", "1441m"] {
            #expect(CalendarDates.length(invalid) == nil)
        }
        for valid in ["24h", "24.0h", "1440m"] {
            #expect(CalendarDates.length(valid) == .minutes(1440))
        }
        #expect(CalendarDates.length("0.1h") == .minutes(6))
    }
}
