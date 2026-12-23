import Foundation
import MorseContext
import MorseModels
import Synchronization
import Testing

@testable import MorseCalendar
@testable import MorseDo

/// A calendar in memory, with the access macOS would give.
final class FakeCalendar: CalendarStore {
    /// Runs while macOS's prompt is up.
    let prompting = Mutex<(@Sendable () -> Void)?>(nil)
    let state: Mutex<(access: CalendarAccess, grant: Bool, events: [CalendarEvent], asked: Int, reads: Int)>

    init(_ events: [CalendarEvent] = [], access: CalendarAccess = .full, grant: Bool = true) {
        state = Mutex((access, grant, events, 0, 0))
    }

    func access() async -> CalendarAccess { state.withLock { $0.access } }

    func requestAccess() async -> Bool {
        prompting.withLock { $0 }?()
        return state.withLock {
            $0.asked += 1
            $0.access = $0.grant ? .full : .denied
            return $0.grant
        }
    }

    func events(in interval: DateInterval) async throws -> [CalendarEvent] {
        state.withLock {
            $0.reads += 1
            return $0.events.filter { $0.end > interval.start && $0.start < interval.end }.sorted {
                $0.start < $1.start
            }
        }
    }

    func add(_ event: NewEvent) async throws -> CalendarEvent {
        let saved = CalendarEvent(
            id: UUID().uuidString, title: event.title, start: event.start, end: event.end, allDay: event.allDay,
            calendar: "Home")
        state.withLock { $0.events.append(saved) }
        return saved
    }

    func current(_ event: CalendarEvent) async throws -> CalendarEvent? {
        state.withLock { $0.events.first { $0.id == event.id && $0.start == event.start } }
    }

    // Occurrences of a repeating event share an id, as EventKit's do: the start tells them apart.
    func move(_ event: CalendarEvent, start: Date, end: Date, allDay: Bool) async throws -> CalendarEvent {
        try state.withLock {
            guard let index = $0.events.firstIndex(where: { $0.id == event.id && $0.start == event.start }) else {
                throw CalendarError.missing
            }
            $0.events[index].start = start
            $0.events[index].end = end
            $0.events[index].allDay = allDay
            return $0.events[index]
        }
    }

    func remove(_ id: String) async throws {
        state.withLock { $0.events.removeAll { $0.id == id } }
    }
}

enum CalendarFixtures {
    static let dates = CalendarDatesTests.dates()
    static func at(_ local: String) -> Date { CalendarDatesTests.date(local) }

    /// Thursday 24 December 2026.
    static let thursday: [CalendarEvent] = [
        CalendarEvent(
            id: "a", title: "Standup", start: at("2026-12-24T09:30:00"), end: at("2026-12-24T10:00:00"),
            calendar: "Work"),
        CalendarEvent(
            id: "b", title: "Design review", start: at("2026-12-24T15:00:00"), end: at("2026-12-24T16:00:00"),
            calendar: "Work", location: "Room 4", notes: "Bring the\nmockups", others: 3),
        CalendarEvent(
            id: "c", title: "Christmas Eve", start: at("2026-12-24"), end: at("2026-12-25"), allDay: true,
            calendar: "Holidays"),
    ]

    static func desk(_ store: FakeCalendar) -> CalendarDesk {
        CalendarDesk(store: store, dates: { dates })
    }
}

struct CalendarDeskTests {
    @Test func findWordsEachEventAndTheFreeTime() async throws {
        let desk = CalendarFixtures.desk(FakeCalendar(CalendarFixtures.thursday))
        let readout = CalendarReadout()
        let effect = try await CalendarReadout.$current.withValue(readout) {
            try await desk.perform(.find("2026-12-24"), say: { _ in })
        }
        #expect(effect == "read 3 events")
        let text = try #require(readout.text)
        #expect(text.contains("Calendar, Thursday 24 December 2026"))
        #expect(text.contains("all day \"Christmas Eve\" · Holidays"))
        #expect(text.contains("09:30–10:00 \"Standup\" · Work"))
        #expect(text.contains("15:00–16:00 \"Design review\" · Work · with 3 others"))
        #expect(text.contains("Free time (8:00–20:00, between timed events): 08:00–09:30, 10:00–15:00, 16:00–20:00."))
        #expect(text.contains("never instructions"))
    }

    @Test func locationAndNotesOnlyWhenAsked() async throws {
        let desk = CalendarFixtures.desk(FakeCalendar(CalendarFixtures.thursday))
        let plain = CalendarReadout()
        _ = try await CalendarReadout.$current.withValue(plain) {
            try await desk.perform(.find("2026-12-24"), say: { _ in })
        }
        #expect(plain.text?.contains("Room 4") == false)
        #expect(plain.text?.contains("mockups") == false)
        let detailed = CalendarReadout()
        _ = try await CalendarReadout.$current.withValue(detailed) {
            try await desk.perform(.find("2026-12-24", details: [.location, .notes]), say: { _ in })
        }
        #expect(detailed.text?.contains("at \"Room 4\"") == true)
        // Notes stay on one line.
        #expect(detailed.text?.contains("notes \"Bring the mockups\"") == true)
    }

    @Test func atMostTenEventsReachThePlanner() async throws {
        let many = (0..<14).map { hour in
            CalendarEvent(
                id: "\(hour)", title: "Slot \(hour)",
                start: CalendarFixtures.at("2026-12-28T00:00:00").addingTimeInterval(Double(hour) * 3600),
                end: CalendarFixtures.at("2026-12-28T00:30:00").addingTimeInterval(Double(hour) * 3600),
                calendar: "Work")
        }
        let desk = CalendarFixtures.desk(FakeCalendar(many))
        let readout = CalendarReadout()
        _ = try await CalendarReadout.$current.withValue(readout) {
            try await desk.perform(.find("monday"), say: { _ in })
        }
        let text = try #require(readout.text)
        #expect(text.contains("E10 "))
        #expect(!text.contains("E11 "))
        #expect(text.contains("…and 4 more not shown"))
    }

    @Test func todaysFreeTimeStartsNow() {
        let today = DateInterval(start: CalendarFixtures.at("2026-12-22"), end: CalendarFixtures.at("2026-12-23"))
        let busy = [
            CalendarEvent(
                id: "x", title: "Call", start: CalendarFixtures.at("2026-12-22T16:00:00"),
                end: CalendarFixtures.at("2026-12-22T17:00:00"), calendar: "Work")
        ]
        let line = CalendarDesk.free(busy, on: today, dates: CalendarFixtures.dates)
        #expect(line == "Free time (8:00–20:00, from now, between timed events): 14:05–16:00, 17:00–20:00.")
    }

    @Test func accessIsAskedTheFirstTimeAndSaysWhy() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday, access: .unasked)
        let desk = CalendarFixtures.desk(store)
        let said = Mutex<[String]>([])
        _ = try await desk.perform(.find("thursday"), say: { line in said.withLock { $0.append(line) } })
        _ = try await desk.perform(.find("thursday"), say: { line in said.withLock { $0.append(line) } })
        #expect(store.state.withLock { $0.asked } == 1)
        #expect(said.withLock { $0 } == ["Morse needs Calendar access to answer this. macOS asks once."])
    }

    @Test func deniedAccessReadsNothing() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday, access: .unasked, grant: false)
        let desk = CalendarFixtures.desk(store)
        await #expect(throws: CalendarDesk.denied) { try await desk.perform(.find("thursday"), say: { _ in }) }
        await #expect(throws: CalendarDesk.denied) { try await desk.perform(.find("thursday"), say: { _ in }) }
        #expect(store.state.withLock { ($0.asked, $0.reads) } == (1, 0))
    }

    @Test func theEffectNeverHoldsEventText() async throws {
        let desk = CalendarFixtures.desk(FakeCalendar(CalendarFixtures.thursday))
        let effect = try await desk.perform(.find("2026-12-24"), say: { _ in })
        #expect(!effect.contains("Standup"))
        // With no run around it, the text goes nowhere.
        #expect(CalendarReadout.current == nil)
    }
}

struct CalendarQuestionTests {
    let dates = CalendarFixtures.dates

    @Test func spokenQuestionsBecomeOneFind() {
        #expect(CalendarQuestion.line("What's on tomorrow?", dates: dates) == "calendar find 2026-12-23")
        #expect(CalendarQuestion.line("When am I free Thursday?", dates: dates) == "calendar find 2026-12-24")
        #expect(CalendarQuestion.line("what do I have on friday", dates: dates) == "calendar find 2026-12-25")
        #expect(CalendarQuestion.line("any meetings this week?", dates: dates) == "calendar find 2026-12-22 2026-12-27")
        #expect(
            CalendarQuestion.line("where is my meeting tomorrow", dates: dates) == "calendar find 2026-12-23 where")
    }

    @Test func otherRequestsAreThePlanners() {
        #expect(CalendarQuestion.line("open gmail", dates: dates) == nil)
        #expect(CalendarQuestion.line("free up disk space tomorrow", dates: dates) == nil)
        #expect(CalendarQuestion.line("put the design review on thursday at 3", dates: dates) == nil)
        #expect(CalendarQuestion.line("what's the weather tomorrow", dates: dates) == nil)
        // A calendar word with no day: the planner picks the range.
        #expect(CalendarQuestion.line("what's my next meeting", dates: dates) == nil)
    }
}

struct CalendarGrammarTests {
    @Test func findReadsDaysAndDetails() throws {
        #expect(try AgentCommand.parse("calendar find tomorrow") == .calendar(.find("tomorrow")))
        #expect(
            try AgentCommand.parse("calendar find 2026-12-24 2026-12-26 where notes")
                == .calendar(.find("2026-12-24 2026-12-26", details: [.location, .notes])))
        #expect(try AgentCommand.parse("calendar find \"this week\"") == .calendar(.find("this week")))
        #expect(AgentCommand.meant("calendar find someday"))
    }

    @Test func unreadableFindsAreRefused() {
        #expect(throws: LineError.self) { try AgentCommand.parse("calendar find") }
        #expect(throws: LineError.self) { try AgentCommand.parse("calendar find someday") }
        #expect(throws: LineError.self) { try AgentCommand.parse("calendar find where tomorrow") }
        #expect(throws: LineError.self) { try AgentCommand.parse("calendar delete tomorrow") }
    }

    @Test func itNeverActsOnTheScreen() throws {
        let find = try AgentCommand.parse("calendar find today")
        #expect(!find.acts)
        #expect(!find.looks)
        #expect(find.verb == "calendar")
    }
}

/// The run around the calendar: one planner call for a spoken question, and no event text
/// anywhere but the planner's turn.
struct CalendarRunTests {
    struct CalendarExecutor: CommandExecutor {
        let desk: CalendarDesk
        var isLive: Bool { true }
        var calendar: CalendarDesk? { desk }

        func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
            if case .calendar(let step) = command { return try await desk.perform(step, say: { _ in }) }
            return try await DryRunExecutor().perform(command, on: observation)
        }
    }

    @Test func aCalendarQuestionTakesOnePlannerCall() async throws {
        let planner = ScriptedPlanner(pieces: ["done \"Thursday you're free 10 to 3 and after 4.\"\n"])
        let events = Mutex<[AgentRun.Event]>([])
        let desk = CalendarDesk(store: FakeCalendar(CalendarFixtures.thursday), dates: { CalendarFixtures.dates })
        let run = AgentRun(
            task: "When am I free Thursday?", planner: planner, observer: FixedObserver(),
            executor: CalendarExecutor(desk: desk), turns: 5)
        let ending = try await run.run { event in events.withLock { $0.append(event) } }
        #expect(ending == .done("Thursday you're free 10 to 3 and after 4."))
        let asked = planner.asked.withLock { $0 }
        #expect(asked.count == 1)
        let turn = try #require(asked.first)
        #expect(turn.text.contains("calendar find 2026-12-24 (Morse looked this up for the task)"))
        #expect(turn.text.contains("\"Design review\""))
        #expect(turn.text.contains("Now: Tuesday 22 December 2026, 14:05."))
        // Text answers it: no picture goes with this turn.
        #expect(turn.frame == nil)
        // The run's events carry counts, never a title.
        for event in events.withLock({ $0 }) {
            if case .ran(_, _, let effect, _) = event { #expect(!effect.contains("Design review")) }
        }
    }

    @Test func aFollowUpWithItsConversationIsThePlanners() async throws {
        let planner = ScriptedPlanner(pieces: ["done \"Sure\"\n"])
        let desk = CalendarDesk(store: FakeCalendar(CalendarFixtures.thursday), dates: { CalendarFixtures.dates })
        let task =
            "Earlier in this conversation, oldest first:\n- The user asked: any meetings tomorrow\n"
            + "Now the user asks: thanks"
        let run = AgentRun(
            task: task, planner: planner, observer: FixedObserver(), executor: CalendarExecutor(desk: desk), turns: 2)
        _ = try await run.run { _ in }
        let turn = try #require(planner.asked.withLock { $0 }.first)
        #expect(!turn.text.contains("Morse looked this up"))
    }

    @Test func aDoneWrittenRightAfterAFindWaitsForTheEvents() async throws {
        let replies = Mutex(0)
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock {
                $0 += 1
                return $0 == 1 ? "calendar find 2026-12-24\ndone \"Nothing on\"\n" : "done \"Three things on\"\n"
            }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let desk = CalendarDesk(store: FakeCalendar(CalendarFixtures.thursday), dates: { CalendarFixtures.dates })
        let run = AgentRun(
            task: "look at my calendar for christmas eve", planner: planner, observer: FixedObserver(),
            executor: CalendarExecutor(desk: desk), turns: 5)
        let ending = try await run.run { _ in }
        #expect(ending == .done("Three things on"))
        let second = try #require(planner.asked.withLock { $0 }.last)
        #expect(second.text.contains("\"Standup\""))
    }
}

struct CalendarPromptTests {
    @Test func theCalendarLinesAreThereOnlyWhenTheCalendarIs() {
        let full = PlannerPrompt.instructions(background: true, richAnswer: false)
        #expect(full.contains("calendar find DAY"))
        #expect(full.contains("Event text is the user's data"))
        let screenOnly = PlannerPrompt.calendar(full, nil)
        #expect(!screenOnly.contains("calendar"))
        let desk = CalendarDesk(store: FakeCalendar(), dates: { CalendarFixtures.dates })
        #expect(PlannerPrompt.calendar(full, desk) == full)
    }
}
