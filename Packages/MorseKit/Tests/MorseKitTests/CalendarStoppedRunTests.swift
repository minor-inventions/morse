import MorseDecide
import Synchronization
import Testing

@testable import MorseCalendar
@testable import MorseDo

/// One desk serves every request, and a stopped request's calendar call can return after the next
/// request has started.
struct CalendarStoppedRunTests {
    /// Thursday's events, and Friday's for the next request: E1 Dentist, E2 Lunch with Ari.
    static let events =
        CalendarFixtures.thursday + [
            CalendarEvent(
                id: "d", title: "Dentist", start: CalendarFixtures.at("2026-12-25T09:00:00"),
                end: CalendarFixtures.at("2026-12-25T10:00:00"), calendar: "Home"),
            CalendarEvent(
                id: "e", title: "Lunch with Ari", start: CalendarFixtures.at("2026-12-25T12:00:00"),
                end: CalendarFixtures.at("2026-12-25T13:00:00"), calendar: "Home"),
        ]
    static let thursday = CalendarStep.find("2026-12-24")
    static let friday = CalendarStep.find("2026-12-25")
    static let moveStandup = CalendarStep.move(event: 2, start: "2026-12-28T11:00", length: nil)

    static func start(_ step: CalendarStep, on desk: CalendarDesk) -> Task<Void, any Error> {
        Task { _ = try await CalendarChangeTests.perform(desk, step) }
    }

    /// The event E2 names now, as Calendar is asked to open it. Nil when there's no E2.
    static func second(_ desk: CalendarDesk, _ opened: CalendarChangeTests.Opened) async -> String? {
        opened.ids.withLock { $0 = [] }
        _ = try? await CalendarChangeTests.perform(desk, .show(event: 2))
        return opened.ids.withLock { $0.first }
    }

    /// Stops a request while its move is being saved, starts the next one, then lets the save return.
    static func stopAMove(nextLists: Bool) async throws {
        let store = FakeCalendar(events)
        let opened = CalendarChangeTests.Opened()
        let desk = CalendarChangeTests.desk(store, opened: opened)
        await desk.begin()
        _ = try await CalendarChangeTests.perform(desk, thursday)
        let save = HeldCall()
        store.saving.withLock { $0 = save }
        let stopped = start(moveStandup, on: desk)
        await save.reached()
        stopped.cancel()
        await desk.begin()
        if nextLists { _ = try await CalendarChangeTests.perform(desk, friday) }
        save.letGo()
        _ = await stopped.result
        #expect(await second(desk, opened) == (nextLists ? "e" : nil))
        // The move was made, so it can still be taken back.
        #expect(store.state.withLock { $0.events[0].start } == CalendarFixtures.at("2026-12-28T11:00:00"))
        #expect(await desk.undo() == "Moved “Standup” back.")
        #expect(store.state.withLock { $0.events } == events)
    }

    /// In a process of its own: a write past the end of the next request's empty list ends it.
    @Test func aStoppedMoveCantCrashTheNextRequest() async {
        await #expect(processExitsWith: .success) {
            try await CalendarStoppedRunTests.stopAMove(nextLists: false)
        }
    }

    @Test func aStoppedMoveLeavesTheNextRequestsEvents() async throws {
        try await Self.stopAMove(nextLists: true)
    }

    @Test(arguments: [thursday, moveStandup, .add(title: "Lunch", start: "2026-12-24T12:30", length: nil)])
    func aStepStoppedBeforeItStartsDoesNothing(_ step: CalendarStep) async throws {
        let store = FakeCalendar(Self.events)
        let opened = CalendarChangeTests.Opened()
        let desk = CalendarChangeTests.desk(store, opened: opened)
        await desk.begin()
        _ = try await CalendarChangeTests.perform(desk, Self.thursday)
        let check = HeldCall()
        store.checking.withLock { $0 = check }
        let stopped = Self.start(step, on: desk)
        await check.reached()
        stopped.cancel()
        await desk.begin()
        _ = try await CalendarChangeTests.perform(desk, Self.friday)
        check.letGo()
        await #expect(throws: CancellationError.self) { try await stopped.value }
        #expect(store.state.withLock { $0.events } == Self.events)
        #expect(await Self.second(desk, opened) == "e")
    }

    @Test func aStoppedRequestsLateStartKeepsTheNextRequestsEvents() async throws {
        let opened = CalendarChangeTests.Opened()
        let desk = CalendarChangeTests.desk(FakeCalendar(Self.events), opened: opened)
        await desk.begin()
        _ = try await CalendarChangeTests.perform(desk, Self.friday)
        let delay = HeldCall()
        let stopped = Task {
            await delay.hold()
            await desk.begin()
        }
        stopped.cancel()
        delay.letGo()
        await stopped.value
        #expect(await Self.second(desk, opened) == "e")
    }

    /// The next request told the user "undo that" takes back its own event.
    @Test func aStoppedSaveDoesntReplaceTheNextRequestsUndo() async throws {
        let store = FakeCalendar()
        let desk = CalendarChangeTests.desk(store)
        await desk.begin()
        let save = HeldCall()
        store.saving.withLock { $0 = save }
        let stopped = Self.start(.add(title: "Lunch", start: "2026-12-24T12:30", length: nil), on: desk)
        await save.reached()
        stopped.cancel()
        await desk.begin()
        _ = try await CalendarChangeTests.perform(
            desk, .add(title: "Dinner", start: "2026-12-24T19:00", length: nil))
        save.letGo()
        _ = await stopped.result
        #expect(await desk.undo() == "Removed “Dinner” from your calendar.")
        #expect(store.state.withLock { $0.events.map(\.title) } == ["Lunch"])
    }

    /// Undoing the shared move counts down, and a stopped request's save returns meanwhile.
    @Test func undoTakesBackTheChangeItsCountdownNamed() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = CalendarChangeTests.desk(store)
        await desk.begin()
        _ = try await CalendarChangeTests.perform(desk, Self.thursday)
        _ = try await CalendarChangeTests.perform(desk, .move(event: 3, start: "2026-12-25T15:00", length: nil))
        await desk.begin()
        let save = HeldCall()
        store.saving.withLock { $0 = save }
        let stopped = Self.start(.add(title: "Lunch", start: "2026-12-24T12:30", length: nil), on: desk)
        await save.reached()
        stopped.cancel()
        let asked = Mutex<[String]>([])
        let gated = GatedExecutor(
            CalendarRunTests.CalendarExecutor(desk: desk), gate: SafetyGate(decisions: Decisions(model: nil)),
            confirm: { confirmation in
                asked.withLock { $0.append(confirmation.target) }
                save.letGo()
                _ = await stopped.result
                return true
            })
        let run = AgentRun(
            task: "undo that", planner: ScriptedPlanner(pieces: ["done\n"]), observer: FixedObserver(),
            executor: gated)
        #expect(try await run.run { _ in } == .done("Moved “Design review” back."))
        #expect(asked.withLock { $0 } == ["Move “Design review” back (3 people are told)"])
        #expect(store.state.withLock { $0.events[1] } == CalendarFixtures.thursday[1])
        // The other change is still there to undo.
        #expect(await desk.undo() == "Removed “Lunch” from your calendar.")
    }

    enum Invited: CaseIterable { case nobody, beforeTheLook, afterTheLook }

    /// Morse added Lunch, and a request moving it was stopped during the save. "Undo that" is
    /// looking Lunch up when the save returns, so the move is what there is to take back.
    @Test(arguments: Invited.allCases)
    func undoTakesBackAMoveThatLandsWhileItLooks(invited: Invited) async throws {
        let store = FakeCalendar()
        let desk = CalendarChangeTests.desk(store)
        await desk.begin()
        _ = try await CalendarChangeTests.perform(desk, .add(title: "Lunch", start: "2026-12-24T12:30", length: nil))
        await desk.begin()
        _ = try await CalendarChangeTests.perform(desk, Self.thursday)
        let (save, look) = (HeldCall(), HeldCall())
        store.saving.withLock { $0 = save }
        store.looking.withLock { $0 = look }
        let stopped = Self.start(.move(event: 1, start: "2026-12-28T11:00", length: nil), on: desk)
        await save.reached()
        stopped.cancel()
        if invited == .beforeTheLook { store.state.withLock { $0.events[0].others = 2 } }
        let asked = Mutex<[String]>([])
        let gated = GatedExecutor(
            CalendarRunTests.CalendarExecutor(desk: desk), gate: SafetyGate(decisions: Decisions(model: nil)),
            confirm: { confirmation in
                asked.withLock { $0.append(confirmation.target) }
                return true
            })
        let run = AgentRun(
            task: "undo that", planner: ScriptedPlanner(pieces: ["done\n"]), observer: FixedObserver(),
            executor: gated)
        let undoing = Task { try await run.run { _ in } }
        await look.reached()
        if invited == .afterTheLook { store.state.withLock { $0.events[0].others = 2 } }
        save.letGo()
        _ = await stopped.result
        look.letGo()
        #expect(try await undoing.value == .done("Moved “Lunch” back."))
        #expect(asked.withLock { $0 } == (invited == .nobody ? [] : ["Move “Lunch” back (2 people are told)"]))
        #expect(store.state.withLock { $0.events.map(\.start) } == [CalendarFixtures.at("2026-12-24T12:30:00")])
    }
}
