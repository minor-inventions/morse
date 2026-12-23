import Foundation
import MorseContext
import MorseDecide
import Synchronization
import Testing

@testable import MorseCalendar
@testable import MorseDo

/// Adding and moving events, the countdown for changes others are told about, and undo.
struct CalendarChangeTests {
    final class Opened: Sendable {
        let ids = Mutex<[String]>([])
    }

    static func desk(_ store: FakeCalendar, opened: Opened = Opened()) -> CalendarDesk {
        CalendarDesk(
            store: store, dates: { CalendarFixtures.dates },
            open: { id in
                opened.ids.withLock { $0.append(id) }
                return true
            })
    }

    static func perform(_ desk: CalendarDesk, _ step: CalendarStep) async throws -> (String, String?) {
        let readout = CalendarReadout()
        let effect = try await CalendarReadout.$current.withValue(readout) {
            try await desk.perform(step, say: { _ in })
        }
        return (effect, readout.text)
    }

    @Test func addPutsAnEventWithNoInviteesAtTheTimeSaid() async throws {
        let store = FakeCalendar()
        let desk = Self.desk(store)
        let (effect, text) = try await Self.perform(
            desk, .add(title: "Design review", start: "thursday at 3", length: nil))
        #expect(effect == "added an event")
        let event = try #require(store.state.withLock { $0.events }.first)
        #expect(event.title == "Design review")
        #expect(event.start == CalendarFixtures.at("2026-12-24T15:00:00"))
        #expect(event.end == CalendarFixtures.at("2026-12-24T16:00:00"))
        #expect(event.others == 0)
        #expect(text?.contains("Added \"Design review\" Thursday 24 December 15:00–16:00") == true)
        #expect(text?.contains("undo that") == true)
        // Never the title in the effect the trace and chat keep.
        #expect(!effect.contains("Design"))
    }

    @Test func lengthsAndAllDayEvents() throws {
        let dates = CalendarFixtures.dates
        let timed = try CalendarDesk.span("2026-12-24T15:00", "1h30m", keeping: nil, dates: dates)
        #expect(timed.1.timeIntervalSince(timed.0) == 90 * 60)
        #expect(timed.2 == false)
        let day = try CalendarDesk.span("friday", nil, keeping: nil, dates: dates)
        #expect(day == (CalendarFixtures.at("2026-12-25"), CalendarFixtures.at("2026-12-26"), true))
        let allDay = try CalendarDesk.span("friday", "allday", keeping: nil, dates: dates)
        #expect(allDay.2)
    }

    @Test func undoTakesBackTheAddedEvent() async throws {
        let store = FakeCalendar()
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .add(title: "Lunch", start: "2026-12-24T12:30", length: "1h"))
        #expect(await desk.undo() == "Removed “Lunch” from your calendar.")
        #expect(store.state.withLock { $0.events }.isEmpty)
        // Once only.
        #expect(await desk.undo() == nil)
    }

    @Test func moveKeepsTheLengthAndUndoMovesItBack() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        // E2 is the Standup: E1 is the all-day holiday, listed first.
        let (_, text) = try await Self.perform(desk, .move(event: 2, start: "friday 11:00", length: nil))
        let moved = try #require(store.state.withLock { $0.events }.first { $0.id == "a" })
        #expect(moved.start == CalendarFixtures.at("2026-12-25T11:00:00"))
        #expect(moved.end == CalendarFixtures.at("2026-12-25T11:30:00"))
        #expect(text?.hasPrefix("Moved E2 to \"Standup\" Friday 25 December 11:00–11:30") == true)
        #expect(await desk.undo() == "Moved “Standup” back.")
        let back = try #require(store.state.withLock { $0.events }.first { $0.id == "a" })
        #expect(back.start == CalendarFixtures.at("2026-12-24T09:30:00"))
    }

    @Test func movingAnEventOthersAreInvitedToWaitsOnTheCountdown() async throws {
        let desk = Self.desk(FakeCalendar(CalendarFixtures.thursday))
        _ = try await Self.perform(desk, .find("2026-12-24"))
        #expect(await desk.confirmation(.move(event: 2, start: "friday 11:00", length: nil)) == nil)
        let shared = try #require(await desk.confirmation(.move(event: 3, start: "friday 15:00", length: nil)))
        #expect(shared.target == "Move “Design review” (3 people are told)")
        #expect(await desk.confirmation(.add(title: "X", start: "friday", length: nil)) == nil)
    }

    @Test func theGatedExecutorCountsDownBeforeASharedMove() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        let asked = Mutex<[String]>([])
        let gated = GatedExecutor(
            CalendarRunTests.CalendarExecutor(desk: desk), gate: SafetyGate(decisions: Decisions(model: nil)),
            confirm: { confirmation in
                asked.withLock { $0.append(confirmation.target) }
                return false
            })
        await #expect(throws: AgentError.stopped) {
            _ = try await gated.perform(
                .calendar(.move(event: 3, start: "friday 15:00", length: nil)), on: AgentFixtures.observation)
        }
        #expect(asked.withLock { $0 } == ["Move “Design review” (3 people are told)"])
        // Stopped: the event stays where it was.
        let event = try #require(store.state.withLock { $0.events }.first { $0.id == "b" })
        #expect(event.start == CalendarFixtures.at("2026-12-24T15:00:00"))
        // A change nobody else hears about goes straight through.
        _ = try await gated.perform(
            .calendar(.move(event: 2, start: "friday 11:00", length: nil)), on: AgentFixtures.observation)
        #expect(asked.withLock { $0.count } == 1)
    }

    @Test func showOpensTheListedEventAndNothingElse() async throws {
        let opened = Opened()
        let desk = Self.desk(FakeCalendar(CalendarFixtures.thursday), opened: opened)
        await #expect(throws: StepRefusal.self) { _ = try await Self.perform(desk, .show(event: 1)) }
        _ = try await Self.perform(desk, .find("2026-12-24"))
        _ = try await Self.perform(desk, .show(event: 3))
        #expect(opened.ids.withLock { $0 } == ["b"])
    }

    @Test func aReadOnlyCalendarIsntChanged() async throws {
        var events = CalendarFixtures.thursday
        events[0].editable = false
        let desk = Self.desk(FakeCalendar(events))
        _ = try await Self.perform(desk, .find("2026-12-24"))
        await #expect(throws: StepRefusal.self) {
            _ = try await Self.perform(desk, .move(event: 2, start: "friday 11:00", length: nil))
        }
    }

    @Test func grammar() throws {
        #expect(
            try AgentCommand.parse("calendar add \"Design review\" \"thursday 15:00\" 1h")
                == .calendar(.add(title: "Design review", start: "thursday 15:00", length: "1h")))
        #expect(
            try AgentCommand.parse("calendar add \"Holiday\" 2026-12-28")
                == .calendar(.add(title: "Holiday", start: "2026-12-28", length: nil)))
        #expect(
            try AgentCommand.parse("calendar move E3 2026-12-25T15:00")
                == .calendar(.move(event: 3, start: "2026-12-25T15:00", length: nil)))
        #expect(try AgentCommand.parse("calendar show e2") == .calendar(.show(event: 2)))
        for bad in [
            "calendar add Design 2026-12-24", "calendar add \"\" tomorrow", "calendar add \"X\" someday",
            "calendar add \"X\" tomorrow forever", "calendar move 3 tomorrow", "calendar move E11 tomorrow",
            "calendar delete E1", "calendar invite E1 \"dana@example.com\"",
        ] {
            #expect(throws: LineError.self, "\(bad)") { try AgentCommand.parse(bad) }
        }
    }

    @Test func undoPhrases() {
        for said in ["Undo that.", "undo", "Morse, undo that", "take it back", "remove that"] {
            #expect(CalendarQuestion.undoPhrase(said), "\(said)")
        }
        for said in ["undo the last edit in my document", "remove the second paragraph"] {
            #expect(!CalendarQuestion.undoPhrase(said), "\(said)")
        }
    }

    @Test func changeRequestsGoToTheAgent() {
        #expect(CalendarQuestion.changes("Put the design review on Thursday at 3"))
        #expect(CalendarQuestion.changes("add lunch with Ari to my calendar"))
        #expect(CalendarQuestion.changes("move my 3 pm meeting to Friday"))
        #expect(CalendarQuestion.changes("schedule a call tomorrow"))
        #expect(!CalendarQuestion.changes("add milk to the shopping list"))
        #expect(!CalendarQuestion.changes("move this window to the left"))
    }
}
