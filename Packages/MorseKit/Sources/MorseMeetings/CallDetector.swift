import Foundation
import MorseTextCore

/// A call in one app: Zoom's own, or a Meet page in Chrome.
public struct Call: Hashable, Sendable {
    public let platform: String
    /// The app it's in, which for a page is the browser.
    public let bundleID: String

    public init(platform: String, bundleID: String) {
        (self.platform, self.bundleID) = (platform, bundleID)
    }
}

/// A meeting app using audio right now.
struct Sighting: Equatable, Sendable {
    let call: Call
    var usesMic: Bool
    var playsAudio: Bool
}

public enum CallEvent: Equatable, Sendable {
    case started(Call)
    case ended(Call)
}

extension Date {
    fileprivate var milliseconds: UInt64 { UInt64(max(0, timeIntervalSince1970 * 1000)) }
}

/// Turns looks at who is using audio into calls starting and ending. When is decided in Core
/// (call.blood), for Omarchy too: not at a microphone test, and not on mute or while switching headphones.
struct CallDetector: Sendable {
    /// Core's, kept here between looks.
    private var calls: [Call: [UInt64]] = [:]

    init() {}

    var isTracking: Bool { !calls.isEmpty }

    mutating func update(_ sightings: [Sighting], cameraOn: Bool, at now: Date) -> [CallEvent] {
        var started: [CallEvent] = []
        var ended: [CallEvent] = []
        for call in Set(calls.keys).union(sightings.map(\.call)) {
            let seen = sightings.filter { $0.call == call }
            let mic: UInt32 = seen.contains(where: \.usesMic) ? 1 : 0
            let plays: UInt32 = seen.contains(where: \.playsAudio) ? 2 : 0
            var state = calls[call] ?? [0, 0]
            switch morse_text_call(mic | plays | (cameraOn ? 4 : 0), now.milliseconds, &state, state.count) {
            case 1: started.append(.started(call))
            case 2: ended.append(.ended(call))
            default: break
            }
            calls[call] = state[0] == 0 ? nil : state
        }
        return ended + started
    }
}

/// When to offer, record and stop, decided in Core (call.blood), for Omarchy too.
struct MeetingRules {
    enum Event {
        /// `byItself` if the user wants calls recorded without being asked.
        case started(Call, byItself: Bool)
        case ended(Call)
        /// The user doesn't want offers any longer.
        case off
        /// No to the offer.
        case no
        case record
        /// The call that goes on, after a `record` without an offer.
        case found(Call)
        case opened(Bool)
        case stop
    }

    enum Command: UInt64 {
        case offer = 1, withdraw
        /// Record once the user is really in the offered call.
        case join
        /// Answer with `opened`.
        case open
        /// Close it and keep nothing.
        case drop
        /// Close it and write it up.
        case finish
    }

    /// Core's, kept here between events.
    private var machine: [UInt64] = [0, 0, 0, 0, 0]
    /// Core knows a call by its place here, from 1.
    private var calls: [Call] = []

    /// A recording with this many silent seconds was forgotten.
    static let forgotten = Double(morse_text_meeting_forgotten()) / 1000

    var offer: Call? { machine[0] == 1 ? calls[Int(machine[1]) - 1] : nil }

    private mutating func number(_ call: Call) -> UInt64 {
        if let index = calls.firstIndex(of: call) { return UInt64(index + 1) }
        calls.append(call)
        return UInt64(calls.count)
    }

    mutating func handle(_ event: Event, at now: Date = .now) -> [Command] {
        let (kind, id): (UInt32, UInt64) =
            switch event {
            case .started(let call, let byItself): (byItself ? 1 : 0, number(call))
            case .ended(let call): (2, number(call))
            case .off: (3, 0)
            case .no: (4, 0)
            case .record: (5, 0)
            case .found(let call): (6, number(call))
            case .opened(let ok): (ok ? 7 : 8, 0)
            case .stop: (9, 0)
            }
        var said = morse_text_meeting(kind, id, now.milliseconds, &machine, machine.count)
        var commands: [Command] = []
        while let command = Command(rawValue: said & 15) {
            commands.append(command)
            said >>= 4
        }
        return commands
    }

    /// A call that goes quiet and comes back looks new. After a no, Morse asks again rather than starting.
    func refuses(_ call: Call, at now: Date = .now) -> Bool {
        guard let index = calls.firstIndex(of: call) else { return false }
        return morse_text_meeting_refuses(UInt64(index + 1), now.milliseconds, machine, machine.count) == 1
    }
}
