import MorseTextCore

/// Turns presses of the dictation key into "listen", "finish" and "discard". The rules are in
/// Blood (`Core/src/key.blood`), the same for Omarchy. This only carries events there and
/// commands back.
///
/// Clock-free: every event carries its time. The app sends `.tick` at `deadline`,
/// and `.sound` about once a second while hands-free.
public struct Trigger: Sendable {
    /// Which keys there are, and whether each is a lone modifier.
    public enum Layout: Equatable, Sendable {
        case oneKey(lone: Bool)
        case twoKeys(holdLone: Bool, tapLone: Bool)
    }

    /// Which configured key an event came from. One-key layouts use `.main`.
    public enum Key: UInt32, Equatable, Sendable { case main, hold, tap }

    public enum Event: Equatable, Sendable {
        case down(Key)
        case up(Key)
        /// Another key or modifier was pressed while a lone key was down:
        /// it's a chord like ⌥e, not a press for Morse.
        case interrupted(Key)
        /// A mouse button went down while a lone dictation key was down.
        case mouseDown(Key)
        case escape
        /// Whether the last second had sound in it. Sent while hands-free.
        case sound(loud: Bool)
        /// Time passed. Send it at `deadline`.
        case tick
        /// The pill was clicked: the same as a tap, whichever keys are set.
        case click
        case practiceDown, practiceUp

        /// As `key_event` in `Core/src/cabi.blood` reads it.
        var code: (kind: UInt32, key: UInt32) {
            switch self {
            case .down(let key): (0, key.rawValue)
            case .up(let key): (1, key.rawValue)
            case .interrupted(let key): (2, key.rawValue)
            case .mouseDown(let key): (3, key.rawValue)
            case .escape: (4, 0)
            case .sound(loud: false): (5, 0)
            case .sound(loud: true): (6, 0)
            case .tick: (7, 0)
            case .click: (8, 0)
            case .practiceDown: (9, 0)
            case .practiceUp: (10, 0)
            }
        }
    }

    public enum Command: UInt64, Equatable, Sendable {
        /// Open the mic.
        case listen = 1
        /// Close the mic and transcribe what was heard.
        case finish
        /// Close the mic and throw the audio away.
        case discard
    }

    public enum State: UInt64, Equatable, Sendable {
        case idle
        /// A key is down and it isn't yet clear whether it's a hold or a tap.
        case pressing
        case practiceHold, holding, handsFree
        /// Hands-free, and the tap key is down: releasing it finishes.
        case stopping
    }

    /// How loud a second has to be to count as sound.
    public static var loud: Float { morse_text_key_loud() }

    public let layout: Layout
    /// Blood's, kept here between events.
    private var machine: [UInt64]

    public init(_ layout: Layout) {
        self.layout = layout
        let keys: UInt64 =
            switch layout {
            case .oneKey(let lone): lone ? 2 : 0
            case .twoKeys(let holdLone, let tapLone): 1 | (holdLone ? 2 : 0) | (tapLone ? 4 : 0)
            }
        machine = [0, 0, 0, 0, keys]
    }

    public var state: State { State(rawValue: machine[0]) ?? .idle }

    public var isListening: Bool { morse_text_key_listening(machine, machine.count) == 1 }

    public var isHandsFree: Bool { state == .handsFree || state == .stopping }

    /// When the app should next send `.tick`, if anything is waiting on time.
    public var deadline: Double? {
        let due = morse_text_key_deadline(machine, machine.count)
        return due == 0 ? nil : Double(due) / 1e9
    }

    /// Back to idle without a command, for when the app couldn't do what was asked.
    public mutating func reset() { self = Trigger(layout) }

    /// Only a pending lone modifier needs a PID, at press and again before listening.
    public mutating func handle(_ event: Event, at time: Double, frontPID: @autoclosure () -> Int32? = nil) -> [Command]
    {
        let (kind, key) = event.code
        let asks = morse_text_key_asks(kind, key, machine, machine.count) == 1
        let front = asks ? frontPID() ?? 0 : 0
        var said = morse_text_key(kind, key, UInt64(max(0, time * 1e9).rounded()), front, &machine, machine.count)
        var commands: [Command] = []
        while said != 0 {
            guard let command = Command(rawValue: said & 3) else {
                assertionFailure("Core asked for something this app can't do")
                break
            }
            commands.append(command)
            said >>= 2
        }
        return commands
    }
}
