import CoreGraphics
import Foundation
import Testing

@testable import MorseShell

@Suite("Morse late at night")
struct LateHoursTests {
    typealias Late = IdleMorse.Tuning.Late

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

    @Test("Late from 23:00 exactly, not a second before")
    func starts() {
        let local = calendar("America/Los_Angeles")
        #expect(!LateHours.covers(date("2026-12-26T22:59:59", in: local), calendar: local))
        #expect(LateHours.covers(date("2026-12-26T23:00", in: local), calendar: local))
        #expect(LateHours.covers(date("2026-12-27T00:00", in: local), calendar: local))
        #expect(LateHours.covers(date("2026-12-27T03:30", in: local), calendar: local))
    }

    @Test("Ordinary again from 05:00 exactly")
    func ends() {
        let local = calendar("Europe/London")
        #expect(LateHours.covers(date("2026-12-27T04:59:59", in: local), calendar: local))
        #expect(!LateHours.covers(date("2026-12-27T05:00", in: local), calendar: local))
        #expect(!LateHours.covers(date("2026-12-27T12:00", in: local), calendar: local))
        #expect(!LateHours.covers(date("2026-12-27T22:00", in: local), calendar: local))
    }

    @Test("The one timer is set for the next 23:00 or 05:00")
    func nextBoundary() {
        let local = calendar("America/Los_Angeles")
        #expect(
            LateHours.next(after: date("2026-12-26T22:59:59", in: local), calendar: local)
                == date("2026-12-26T23:00", in: local))
        #expect(
            LateHours.next(after: date("2026-12-26T23:00", in: local), calendar: local)
                == date("2026-12-27T05:00", in: local))
        #expect(
            LateHours.next(after: date("2026-12-27T01:00", in: local), calendar: local)
                == date("2026-12-27T05:00", in: local))
        #expect(
            LateHours.next(after: date("2026-12-27T04:59:59", in: local), calendar: local)
                == date("2026-12-27T05:00", in: local))
        #expect(
            LateHours.next(after: date("2026-12-27T05:00", in: local), calendar: local)
                == date("2026-12-27T23:00", in: local))
    }

    @Test("A clock change night still switches at 23:00 and 05:00 local")
    func daylightSaving() {
        // In New York the clocks go forward at 02:00 on March 14, 2027, inside the late hours.
        let local = calendar("America/New_York")
        let ends = LateHours.next(after: date("2027-03-14T01:30", in: local), calendar: local)
        #expect(ends == date("2027-03-14T05:00", in: local))
        #expect(!LateHours.covers(ends, calendar: local))
        #expect(LateHours.covers(ends.addingTimeInterval(-1), calendar: local))
    }

    @Test("It follows the Mac's own time zone, not UTC")
    func localTime() {
        let tokyo = calendar("Asia/Tokyo"), london = calendar("Europe/London")
        // 23:30 in Tokyo is 14:30 in London, in winter.
        let moment = date("2026-12-26T23:30", in: tokyo)
        #expect(LateHours.covers(moment, calendar: tokyo))
        #expect(!LateHours.covers(moment, calendar: london))
        #expect(LateHours.next(after: moment, calendar: london) == date("2026-12-26T23:00", in: london))
    }

    @Test("Late at night the open eyes are 60% as tall, with widening on top")
    func heavyLids() {
        let head = IdleMorse.Head.tab(depth: 21.5)
        var morse = IdleMorse()
        let pointer = CGPoint(x: 500, y: 1000)
        morse.look(at: pointer, head: pointer)
        let awake = IdleMorse.Eyes(morse.look, in: head)
        morse.lateNight = true
        #expect(morse.look.lids == Late.lids)
        let late = IdleMorse.Eyes(morse.look, in: head)
        #expect(late.widen == awake.widen && late.widen > 0)
        let unit = head.size.height / 18.5
        let normal = head.rects(awake)[0].height, heavy = head.rects(late)[0].height
        #expect(abs(normal - (5.75 * unit + awake.widen)) < 0.0001)
        #expect(abs(heavy - (5.75 * unit * 0.6 + awake.widen)) < 0.0001)
        // Still looking the same way.
        #expect(head.rects(late)[0].midX == head.rects(awake)[0].midX)
    }

    @Test("Asleep still wins: the same closed lines late at night")
    func sleepWins() {
        let head = IdleMorse.Head.tab(depth: 21.5)
        var morse = IdleMorse()
        morse.lock(true, at: 0)
        let asleep = head.rects(IdleMorse.Eyes(morse.look, in: head))
        morse.lateNight = true
        #expect(head.rects(IdleMorse.Eyes(morse.look, in: head)) == asleep)
    }

    @Test("With Reduce Motion the lids are heavy and the eyes stay centred")
    func reduceMotion() {
        var morse = IdleMorse(reduceMotion: true)
        morse.lateNight = true
        morse.look(at: CGPoint(x: 520, y: 990), head: CGPoint(x: 500, y: 1000))
        #expect(morse.look.lids == Late.lids)
        #expect(morse.look.gaze == .zero && morse.look.widen == 0)
        #expect(!morse.blinks)
    }

    @Test("Late at night the eyes settle 1.4× slower and blink 1.3× less often")
    func slower() {
        #expect(IdleMorse.settle(lateNight: false) == IdleMorse.Tuning.settle)
        #expect(abs(IdleMorse.settle(lateNight: true) - 0.098) < 0.000_001)
        for random in [0.0, 0.5, 1] {
            let day = IdleMorse.blinkDelay(first: false, random: random)
            let night = IdleMorse.blinkDelay(first: false, random: random, lateNight: true)
            #expect(abs(night - day * 1.3) < 0.000_001)
            // The first blink after the pointer arrives comes as soon as ever.
            #expect(
                IdleMorse.blinkDelay(first: true, random: random, lateNight: true)
                    == IdleMorse.blinkDelay(first: true, random: random))
        }
        var fast = IdleMorse.Eyes(), slow = IdleMorse.Eyes(), target = IdleMorse.Eyes()
        target.gaze = CGSize(width: 1, height: 0)
        _ = fast.settle(toward: target, over: 0.05)
        _ = slow.settle(toward: target, over: 0.05, constant: IdleMorse.settle(lateNight: true))
        #expect(slow.gaze.width < fast.gaze.width && slow.gaze.width > 0)
    }
}
