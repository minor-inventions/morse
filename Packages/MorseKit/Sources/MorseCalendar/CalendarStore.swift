import EventKit
import Foundation

/// One event on the Mac's calendars, as Morse reads it. Its text is the user's data: it goes
/// only to the assistant's own model, in the turn that asked for it, and never into a log.
public struct CalendarEvent: Sendable, Equatable {
    /// EventKit's identifier, to find the same event again in this run.
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    /// The calendar's name: "Work", "Home", an account's calendar.
    public var calendar: String
    public var location: String?
    public var notes: String?
    /// People invited besides the user: changing the event tells them.
    public var others: Int
    /// Local only. Compare the actual guests even if the headcount stays the same.
    var guestURLs: [String] = []
    /// Whether its calendar lets the user change it.
    public var editable: Bool
    /// Whether it's set to show as Free: listed, but it takes up no time.
    public var free: Bool

    public init(
        id: String, title: String, start: Date, end: Date, allDay: Bool = false, calendar: String,
        location: String? = nil, notes: String? = nil, others: Int = 0, editable: Bool = true,
        free: Bool = false
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.calendar = calendar
        self.location = location
        self.notes = notes
        self.others = others
        self.editable = editable
        self.free = free
    }
}

/// An event Morse is asked to add: never with invitees.
public struct NewEvent: Sendable, Equatable {
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool

    public init(title: String, start: Date, end: Date, allDay: Bool = false) {
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
    }
}

/// What macOS lets Morse do with the calendars.
public enum CalendarAccess: Sendable, Equatable {
    /// Never asked: the first task that needs it asks.
    case unasked
    case full
    /// The user turned it off, or a policy did.
    case denied
}

public enum CalendarError: Error, Sendable, Equatable {
    /// No event with that identifier any more.
    case missing
    /// The event no longer matches the snapshot the gate checked.
    case changed
    /// Its calendar is read-only.
    case readOnly
    /// No calendar takes new events.
    case noCalendar
    /// EventKit refused the change.
    case refused
}

/// The Mac's calendars, behind a protocol so tests run without a real one.
public protocol CalendarStore: Sendable {
    func access() async -> CalendarAccess
    /// Asks macOS once. True when access is now full.
    func requestAccess() async -> Bool
    /// Every event that overlaps `interval`, on every calendar on the Mac, earliest first.
    func events(in interval: DateInterval) async throws -> [CalendarEvent]
    /// Adds the event to the default calendar for new events and returns it as saved.
    func add(_ event: NewEvent) async throws -> CalendarEvent
    /// The event as it is now (this occurrence of a repeating one), or nil when it's gone.
    func current(_ event: CalendarEvent) async throws -> CalendarEvent?
    /// Moves only this occurrence and returns it as saved. Both move and remove must reject
    /// a changed event, including a change in guests, at the point of the write.
    func move(_ event: CalendarEvent, start: Date, end: Date, allDay: Bool) async throws -> CalendarEvent
    /// Takes back an event Morse itself just added: only undo reaches this.
    func remove(_ event: CalendarEvent) async throws
}

/// The calendars macOS keeps: iCloud, and any Google or Exchange account added in System Settings.
public actor EventKitCalendar: CalendarStore {
    private let store = EKEventStore()

    public init() {}

    public func access() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .full
        case .notDetermined: .unasked
        // Write-only can add but can't read back, find or undo: Morse asks for full access.
        default: .denied
        }
    }

    public func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) == true
    }

    public func events(in interval: DateInterval) throws -> [CalendarEvent] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).sorted { $0.startDate < $1.startDate }.map(Self.read)
    }

    public func add(_ new: NewEvent) throws -> CalendarEvent {
        guard let calendar = store.defaultCalendarForNewEvents else { throw CalendarError.noCalendar }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = new.title
        Self.set(event, start: new.start, end: new.end, allDay: new.allDay)
        do { try store.save(event, span: .thisEvent, commit: true) } catch { throw CalendarError.refused }
        return Self.read(event)
    }

    public func current(_ event: CalendarEvent) -> CalendarEvent? { find(event).map(Self.read) }

    public func move(_ moving: CalendarEvent, start: Date, end: Date, allDay: Bool) throws -> CalendarEvent {
        let event = try unchanged(moving)
        Self.set(event, start: start, end: end, allDay: allDay)
        do { try store.save(event, span: .thisEvent, commit: true) } catch { throw CalendarError.refused }
        return Self.read(event)
    }

    public func remove(_ removing: CalendarEvent) throws {
        let event = try unchanged(removing)
        do { try store.remove(event, span: .thisEvent, commit: true) } catch { throw CalendarError.refused }
    }

    /// Check the very EventKit object we're about to change, without yielding before the save.
    private func unchanged(_ expected: CalendarEvent) throws -> EKEvent {
        guard let event = find(expected) else { throw CalendarError.missing }
        guard event.calendar?.allowsContentModifications == true else { throw CalendarError.readOnly }
        guard Self.read(event) == expected else { throw CalendarError.changed }
        return event
    }

    /// The event Morse read before. Every occurrence of a repeating event has the same identifier,
    /// and looking that up gives the first one, so the occurrence is found by its start.
    private func find(_ event: CalendarEvent) -> EKEvent? {
        let around = store.predicateForEvents(
            withStart: event.start.addingTimeInterval(-1), end: max(event.start, event.end).addingTimeInterval(1),
            calendars: nil)
        if let same = store.events(matching: around).first(where: {
            $0.eventIdentifier == event.id && $0.startDate == event.start
        }) {
            return same
        }
        // Its time changed since. Only an event that doesn't repeat is still surely the same one.
        guard let moved = store.event(withIdentifier: event.id), !moved.hasRecurrenceRules, !moved.isDetached else {
            return nil
        }
        return moved
    }

    /// Sets when the event is. All-day goes on last: while it's on, EventKit counts an end at
    /// midnight as one more day.
    static func set(_ event: EKEvent, start: Date, end: Date, allDay: Bool) {
        event.isAllDay = false
        event.startDate = start
        event.endDate = end
        event.isAllDay = allDay
    }

    private static func read(_ event: EKEvent) -> CalendarEvent {
        let guests = (event.attendees ?? []).filter { !$0.isCurrentUser }
        var result = CalendarEvent(
            id: event.eventIdentifier ?? event.calendarItemIdentifier, title: event.title ?? "",
            start: event.startDate, end: event.endDate, allDay: event.isAllDay,
            calendar: event.calendar?.title ?? "", location: event.location.flatMap { $0.isEmpty ? nil : $0 },
            notes: event.notes.flatMap { $0.isEmpty ? nil : $0 }, others: guests.count,
            editable: event.calendar?.allowsContentModifications == true, free: event.availability == .free)
        result.guestURLs = guests.map { $0.url.absoluteString }.sorted()
        return result
    }
}
