import EventKit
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

    @Test("A question about the calendar only looks; one that also asks for a change doesn't")
    func onlyAsks() {
        for task in [
            "what's on tomorrow?", "when am I free Thursday", "show my meetings today and tomorrow",
            "Am I free between 2 and 3 tomorrow?", "am I free between two and three tomorrow",
            "do I have a meeting with Ana and Ben tomorrow", "do i have a meeting with ana and ben tomorrow",
            "do i have a meeting with ana and ben the day after tomorrow", "what's on monday and what's on the 5th",
            "do I have a meeting and a call tomorrow",
            "Am I free tomorrow between two and three my time?",
            "Am I free tomorrow at five to shower and change?", "am I free to pack and move on friday",
        ] {
            #expect(CalendarQuestion.onlyAsks(task), "\(task)")
        }
        for task in [
            "show my meetings tomorrow and push the last one back an hour", "show my meetings and move the last one",
            "what's on tomorrow and then please cancel lunch", "what's on tomorrow and nudge my standup to ten",
            "what's on tomorrow and change my meeting to six", "what's on tomorrow and email ana",
            "move my meeting to noon", "add lunch to my calendar",
        ] {
            #expect(!CalendarQuestion.onlyAsks(task), "\(task)")
        }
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
        #expect(await desk.check(.move(event: 2, start: "friday 11:00", length: nil)).verdict == .go)
        let shared = await desk.check(.move(event: 3, start: "friday 15:00", length: nil)).verdict
        #expect(shared == .confirm(Confirmation(target: "Move “Design review” (3 people are told)", source: "rules")))
        #expect(await desk.check(.add(title: "X", start: "friday", length: nil)).verdict == .go)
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

    @Test(arguments: [nil, "1h"])
    func aMoveToADayKeepsTheTimeOfDay(length: String?) async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        _ = try await Self.perform(desk, .move(event: 2, start: "friday", length: length))
        let moved = try #require(store.state.withLock { $0.events }.first { $0.id == "a" })
        #expect(moved.start == CalendarFixtures.at("2026-12-25T09:30:00"))
        #expect(moved.end.timeIntervalSince(moved.start) == (length == nil ? 30 : 60) * 60)
        #expect(!moved.allDay)
    }

    @Test func movingARepeatingEventMovesTheOccurrenceListed() async throws {
        let weekly = ["2026-12-17", "2026-12-24"].map {
            CalendarEvent(
                id: "weekly", title: "1:1", start: CalendarFixtures.at($0 + "T11:00:00"),
                end: CalendarFixtures.at($0 + "T11:30:00"), calendar: "Work")
        }
        let store = FakeCalendar(weekly)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        _ = try await Self.perform(desk, .move(event: 1, start: "2026-12-25T14:00", length: nil))
        #expect(
            store.state.withLock { $0.events.map(\.start) }
                == [CalendarFixtures.at("2026-12-17T11:00:00"), CalendarFixtures.at("2026-12-25T14:00:00")])
        _ = await desk.undo()
        #expect(store.state.withLock { $0.events } == weekly)
    }

    @Test func aMoveChangesAllDayAndUndoRestoresIt() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        _ = try await Self.perform(desk, .move(event: 2, start: "friday", length: "allday"))
        #expect(store.state.withLock { $0.events[0].allDay })
        _ = await desk.undo()
        #expect(store.state.withLock { $0.events } == CalendarFixtures.thursday)
        // And an all-day event given a time is timed.
        _ = try await Self.perform(desk, .move(event: 1, start: "2026-12-24T15:00", length: nil))
        #expect(store.state.withLock { !$0.events[2].allDay })
        _ = await desk.undo()
        #expect(store.state.withLock { $0.events } == CalendarFixtures.thursday)
    }

    /// The end as EventKit gives it (the last second) and as a midnight.
    @Test(arguments: ["2026-12-26T23:59:59", "2026-12-27T00:00:00"])
    func aThreeDayEventStaysThreeDays(end: String) async throws {
        let trip = CalendarEvent(
            id: "t", title: "Trip", start: CalendarFixtures.at("2026-12-24"), end: CalendarFixtures.at(end),
            allDay: true, calendar: "Home")
        let store = FakeCalendar([trip])
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        let (_, text) = try await Self.perform(desk, .move(event: 1, start: "2026-12-28", length: nil))
        let moved = try #require(store.state.withLock { $0.events }.first)
        #expect(moved.start == CalendarFixtures.at("2026-12-28") && moved.end == CalendarFixtures.at("2026-12-31"))
        #expect(text?.contains("Monday 28 December to Wednesday 30 December all day") == true)
    }

    /// EventKit itself, on an event that's never saved.
    @Test func eventKitKeepsTheDaysOfAnAllDayEvent() {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_798_200_000))
        let event = EKEvent(eventStore: EKEventStore())
        for days in [1, 3, 1] {
            let end = calendar.date(byAdding: .day, value: days, to: day)!
            EventKitCalendar.set(event, start: day, end: end, allDay: true)
            #expect(event.isAllDay && event.startDate == day)
            #expect(event.endDate > end.addingTimeInterval(-2) && event.endDate <= end)
        }
        EventKitCalendar.set(event, start: day, end: day.addingTimeInterval(3600), allDay: false)
        #expect(!event.isAllDay && event.endDate == day.addingTimeInterval(3600))
    }

    @Test func aRequestCantUseAnEarlierRequestsNumbers() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        let run = AgentRun(
            task: "move it to friday", planner: ScriptedPlanner(pieces: ["calendar move E2 2026-12-25T11:00\n"]),
            observer: FixedObserver(), executor: CalendarRunTests.CalendarExecutor(desk: desk), turns: 1)
        let refused = Mutex<[String]>([])
        _ = try? await run.run { event in
            if case .refused(_, _, let refusal, _) = event { refused.withLock { $0.append(refusal.reason) } }
        }
        #expect(refused.withLock { $0 }.first == "there's no E2: find the events first")
        #expect(store.state.withLock { $0.events } == CalendarFixtures.thursday)
    }

    @Test(arguments: [false, true])
    func undoingASharedMoveWaitsOnTheCountdown(goes: Bool) async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        _ = try await Self.perform(desk, .move(event: 3, start: "2026-12-25T15:00", length: nil))
        // Another desk's undo clears this process-wide time. This desk still has its own change.
        CalendarDesk.undoable.withLock { $0 = nil }
        let asked = Mutex<[String]>([])
        let gated = GatedExecutor(
            CalendarRunTests.CalendarExecutor(desk: desk), gate: SafetyGate(decisions: Decisions(model: nil)),
            confirm: { confirmation in
                asked.withLock { $0.append(confirmation.target) }
                return goes
            })
        let planner = ScriptedPlanner(pieces: ["done\n"])
        let run = AgentRun(task: "undo that", planner: planner, observer: FixedObserver(), executor: gated)
        if goes {
            #expect(try await run.run { _ in } == .done("Moved “Design review” back."))
            #expect(store.state.withLock { $0.events } == CalendarFixtures.thursday)
        } else {
            await #expect(throws: AgentError.stopped) { _ = try await run.run { _ in } }
            #expect(store.state.withLock { $0.events[1].start } == CalendarFixtures.at("2026-12-25T15:00:00"))
            // Still there to undo.
            let made = try #require(await desk.recent)
            #expect(await desk.prepareUndo(made)?.confirmation != nil)
        }
        #expect(asked.withLock { $0 } == ["Move “Design review” back (3 people are told)"])
        #expect(planner.asked.withLock { $0.isEmpty })
    }

    @Test func undoingAnAddCountsDownOnceSomeoneWasInvited() async throws {
        let store = FakeCalendar()
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .add(title: "Lunch", start: "2026-12-24T12:30", length: nil))
        let made = try #require(await desk.recent)
        #expect(await desk.prepareUndo(made)?.confirmation == nil)
        store.state.withLock { $0.events[0].others = 1 }
        #expect(await desk.prepareUndo(made)?.confirmation?.target == "Remove “Lunch” (1 person is told)")
    }

    @Test func stoppingDuringThePermissionPromptAddsNothing() async throws {
        let store = FakeCalendar(access: .unasked)
        let desk = Self.desk(store)
        let task = Mutex<Task<Void, any Error>?>(nil)
        store.prompting.withLock { $0 = { task.withLock { $0?.cancel() } } }
        let adding = task.withLock { task in
            let adding = Task { _ = try await Self.perform(desk, .add(title: "Lunch", start: "friday", length: nil)) }
            task = adding
            return adding
        }
        await #expect(throws: CancellationError.self) { try await adding.value }
        #expect(store.state.withLock { $0.asked == 1 && $0.access == .full && $0.events.isEmpty })
    }

    @Test func theTraceKeepsNoTitle() {
        for line in [
            "calendar add \"Biopsy\" friday", "Calendar  ADD \"Biopsy\" someday", "calendar \"Biopsy\" friday",
        ] {
            #expect(LiveTrace.line(.unreadable(line: line, LineError("no"), at: 1)).line?.contains("Biopsy") == false)
        }
        #expect(LiveTrace.kept("calendar move E2 friday") == "calendar move E2 friday")
        #expect(LiveTrace.kept("click #2") == "click #2")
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
        #expect(CalendarQuestion.changes("schedule a call thursday or friday"))
        #expect(!CalendarQuestion.changes("add milk to the shopping list"))
        #expect(!CalendarQuestion.changes("move this window to the left"))
    }
}

extension CalendarChangeTests {
    @Test func auditInviteesAddedSinceFind() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .find("2026-12-24"))
        store.state.withLock { $0.events[0].others = 1 }
        let gated = GatedExecutor(
            CalendarRunTests.CalendarExecutor(desk: desk), gate: SafetyGate(decisions: Decisions(model: nil)),
            confirm: { _ in false })
        await #expect(throws: StepRefusal.self) {
            _ = try await gated.perform(
                .calendar(.move(event: 2, start: "friday 11:00", length: nil)), on: AgentFixtures.observation)
        }
        #expect(store.state.withLock { $0.events[0].start } == CalendarFixtures.thursday[0].start)
    }
}

extension CalendarDesk {
    /// Direct test calls can undo only changes that need no countdown.
    func undo() async -> String? {
        guard let recent, let target = await prepareUndo(recent), target.confirmation == nil else { return nil }
        return await undo(target)
    }
}
