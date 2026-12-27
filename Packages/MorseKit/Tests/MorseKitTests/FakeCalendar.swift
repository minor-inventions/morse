import Foundation
import Synchronization

@testable import MorseCalendar

/// A store call the test keeps from returning. Like EventKit's, it doesn't end when its caller is
/// cancelled.
final class HeldCall: Sendable {
    private let arrival = AsyncStream<Void>.makeStream()
    private let release = AsyncStream<Void>.makeStream()

    func hold() async {
        arrival.continuation.finish()
        await Task { [stream = release.stream] in for await _ in stream {} }.value
    }

    /// Returns once the call is being held.
    func reached() async { for await _ in arrival.stream {} }
    func letGo() { release.continuation.finish() }
}

/// A calendar in memory, with the access macOS would give.
final class FakeCalendar: CalendarStore {
    /// Holds the next access check, the next look at an event once it's read, or the next add or
    /// move once its change is made.
    let checking = Mutex<HeldCall?>(nil)
    let looking = Mutex<HeldCall?>(nil)
    let saving = Mutex<HeldCall?>(nil)
    /// Runs while macOS's prompt is up.
    let prompting = Mutex<(@Sendable () -> Void)?>(nil)
    let state: Mutex<(access: CalendarAccess, grant: Bool, events: [CalendarEvent], asked: Int, reads: Int)>

    init(_ events: [CalendarEvent] = [], access: CalendarAccess = .full, grant: Bool = true) {
        state = Mutex((access, grant, events, 0, 0))
    }

    func access() async -> CalendarAccess {
        await Self.take(checking)?.hold()
        return state.withLock { $0.access }
    }

    private static func take(_ held: borrowing Mutex<HeldCall?>) -> HeldCall? {
        held.withLock { held in
            defer { held = nil }
            return held
        }
    }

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
        await Self.take(saving)?.hold()
        return saved
    }

    func current(_ event: CalendarEvent) async throws -> CalendarEvent? {
        // Like EventKit's, one that doesn't repeat is found wherever it has moved to.
        let found = state.withLock { state in
            let same = state.events.filter { $0.id == event.id }
            return same.first { $0.start == event.start } ?? (same.count == 1 ? same.first : nil)
        }
        await Self.take(looking)?.hold()
        return found
    }

    // Occurrences of a repeating event share an id, as EventKit's do: the start tells them apart.
    func move(_ event: CalendarEvent, start: Date, end: Date, allDay: Bool) async throws -> CalendarEvent {
        let moved: CalendarEvent = try state.withLock {
            guard let index = $0.events.firstIndex(where: { $0.id == event.id && $0.start == event.start }) else {
                throw CalendarError.missing
            }
            guard $0.events[index] == event else { throw CalendarError.changed }
            $0.events[index].start = start
            $0.events[index].end = end
            $0.events[index].allDay = allDay
            return $0.events[index]
        }
        await Self.take(saving)?.hold()
        return moved
    }

    func remove(_ event: CalendarEvent) async throws {
        try state.withLock {
            guard let index = $0.events.firstIndex(of: event) else { throw CalendarError.changed }
            $0.events.remove(at: index)
        }
    }
}
