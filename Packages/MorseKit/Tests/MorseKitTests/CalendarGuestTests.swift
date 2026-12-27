import MorseDecide
import Testing

@testable import MorseCalendar
@testable import MorseDo

extension CalendarChangeTests {
    @Test func replacingOneGuestDuringTheCountdownStopsTheMove() async throws {
        let store = FakeCalendar(CalendarFixtures.thursday)
        let desk = Self.desk(store)
        store.state.withLock { $0.events[1].guestURLs = ["one", "two", "three"] }
        _ = try await Self.perform(desk, .find("2026-12-24"))
        let gated = GatedExecutor(
            CalendarRunTests.CalendarExecutor(desk: desk), gate: SafetyGate(decisions: Decisions(model: nil)),
            confirm: { _ in
                store.state.withLock { $0.events[1].guestURLs[0] = "four" }
                return true
            })
        await #expect(throws: StepRefusal.self) {
            _ = try await gated.perform(
                .calendar(.move(event: 3, start: "friday 11:00", length: nil)), on: AgentFixtures.observation)
        }
        #expect(store.state.withLock { $0.events[1].start } == CalendarFixtures.thursday[1].start)
        #expect(await desk.recent == nil)
    }

    @Test(arguments: [false, true])
    func anotherInviteDuringUndoStopsTheWrite(moved: Bool) async throws {
        let store = FakeCalendar()
        let desk = Self.desk(store)
        _ = try await Self.perform(desk, .add(title: "Lunch", start: "2026-12-24T12:30", length: nil))
        if moved {
            _ = try await Self.perform(desk, .find("2026-12-24"))
            _ = try await Self.perform(desk, .move(event: 1, start: "friday 11:00", length: nil))
        }
        store.state.withLock { $0.events[0].others = 1 }
        let before = store.state.withLock { $0.events.map(\.start) }
        let gated = GatedExecutor(
            CalendarRunTests.CalendarExecutor(desk: desk), gate: SafetyGate(decisions: Decisions(model: nil)),
            confirm: { _ in
                store.state.withLock { $0.events[0].others = 2 }
                return true
            })
        let run = AgentRun(
            task: "undo that", planner: ScriptedPlanner(pieces: []), observer: FixedObserver(), executor: gated)
        #expect(try await run.run { _ in } == .done(CalendarDesk.undoFailed))
        #expect(store.state.withLock { $0.events.map(\.start) } == before)
        let recent = try #require(await desk.recent)
        #expect(await desk.prepareUndo(recent)?.confirmation?.target.contains("2 people") == true)
    }

    @Test func invalidLengthDoesNotBecomeTheDefaultHour() async throws {
        let store = FakeCalendar()
        let desk = Self.desk(store)
        await #expect(throws: StepRefusal.self) {
            _ = try await Self.perform(desk, .add(title: "Lunch", start: "friday 11:00", length: "0.0h"))
        }
        #expect(store.state.withLock { $0.events.isEmpty })
    }
}
