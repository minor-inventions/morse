/// Turns presses of the dictation key into "listen", "finish" and "discard".
///
/// One key does both by default: a press shorter than `tapLength` is a tap
/// (listen hands-free until tapped again), a longer one is a hold (listen until
/// released). With two keys, one only holds and the other only taps.
///
/// A key that's a modifier on its own (right ⌥, Fn…) is "lone": the mic opens
/// only once the press is clearly meant for Morse, so typing ⌥e never opens it.
/// A held lone key starts listening after `tapLength`; a tapped one on release.
///
/// Pure and clock-free: every event carries its time, so it's tested by
/// feeding it key presses. The app sends `.tick` at `deadline`,
/// and `.sound` about once a second while hands-free.
public struct Trigger: Sendable {
    /// Which keys there are, and whether each is a lone modifier.
    public enum Layout: Equatable, Sendable {
        case oneKey(lone: Bool)
        case twoKeys(holdLone: Bool, tapLone: Bool)
    }

    /// Which configured key an event came from. One-key layouts use `.main`.
    public enum Key: Equatable, Sendable { case main, hold, tap }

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
        /// The wake word was heard: listen hands-free, as after a tap.
        case wake
        /// Hands-free listening that the wake word started is over: a long pause, or
        /// "done" and a pause (MorseWake's `DictationEnd`).
        case ended
    }

    public enum Command: Equatable, Sendable {
        /// Open the mic.
        case listen
        /// Close the mic and transcribe what was heard.
        case finish
        /// Close the mic and throw the audio away.
        case discard
    }

    public enum State: Equatable, Sendable {
        case idle
        /// A key is down and it isn't yet clear whether it's a hold or a tap.
        /// Only a lone modifier waits to listen. Keep its original process until then.
        case pressing(Key, since: Double, deferredPID: Int32?)
        case holding(Key, since: Double)
        case handsFree(lastSound: Double)
        /// Hands-free, and the tap key is down: releasing it finishes.
        case stopping(Key, lastSound: Double)
    }

    /// Presses shorter than this are taps.
    public static let tapLength = 0.3
    /// Hands-free stops on its own after this long without sound.
    public static let silenceLimit = 120.0

    public let layout: Layout
    public private(set) var state = State.idle

    public init(_ layout: Layout) { self.layout = layout }

    public var isListening: Bool {
        switch state {
        case .idle: false
        case .pressing(_, _, let deferredPID): deferredPID == nil
        case .holding, .handsFree, .stopping: true
        }
    }

    public var isHandsFree: Bool {
        switch state {
        case .handsFree, .stopping: true
        default: false
        }
    }

    /// When the app should next send `.tick`, if anything is waiting on time.
    public var deadline: Double? {
        switch state {
        case .pressing(let key, let since, _) where canHold(key): since + Self.tapLength
        case .handsFree(let lastSound), .stopping(_, let lastSound): lastSound + Self.silenceLimit
        default: nil
        }
    }

    /// Back to idle without a command, for when the app couldn't do what was asked.
    public mutating func reset() { state = .idle }

    /// Only a pending lone modifier needs a PID, at press and again before listening.
    public mutating func handle(_ event: Event, at time: Double, frontPID: @autoclosure () -> Int32? = nil) -> [Command]
    {
        // Check before expire: even an up arriving after the deadline can open the mic.
        if case .pressing(_, _, let pid?) = state, frontPID() != pid {
            reset()
            return []
        }
        var commands = expire(at: time)
        switch (state, event) {
        case (_, .escape):
            if isListening { commands.append(.discard) }
            state = .idle

        case (.idle, .down(let key)):
            if canHold(key) || canTap(key) {
                if isLone(key) {
                    guard let pid = frontPID(), pid > 0 else { return commands }
                    state = .pressing(key, since: time, deferredPID: pid)
                } else {
                    state = .pressing(key, since: time, deferredPID: nil)
                    commands.append(.listen)
                }
            }

        case (.pressing(let key, _, let pid), .up(let other)) where other == key:
            if canTap(key) {
                state = .handsFree(lastSound: time)
                if pid != nil { commands.append(.listen) }
            } else {
                state = .idle
                if pid == nil { commands.append(.finish) }
            }

        case (.pressing(let key, _, let pid), .interrupted(let other)) where other == key,
            (.pressing(let key, _, let pid), .mouseDown(let other)) where other == key:
            state = .idle
            if pid == nil { commands.append(.discard) }

        case (.holding(let key, _), .up(let other)) where other == key:
            state = .idle
            commands.append(.finish)

        // After a second the hold is deliberate. A click can move focus without
        // throwing away the take. Keyboard chords and Esc still cancel it.
        case (.holding(_, let since), .mouseDown) where time >= since + 1:
            break

        case (.holding(let key, _), .interrupted(let other)) where other == key,
            (.holding(let key, _), .mouseDown(let other)) where other == key:
            state = .idle
            commands.append(.discard)

        case (.handsFree(let lastSound), .down(let key)) where canTap(key):
            state = .stopping(key, lastSound: lastSound)

        case (.idle, .click):
            state = .handsFree(lastSound: time)
            commands.append(.listen)

        case (.handsFree, .click), (.handsFree, .ended):
            state = .idle
            commands.append(.finish)

        case (.idle, .wake):
            state = .handsFree(lastSound: time)
            commands.append(.listen)

        case (.handsFree, .sound(loud: true)):
            state = .handsFree(lastSound: time)

        case (.stopping(let key, _), .up(let other)) where other == key:
            state = .idle
            commands.append(.finish)

        case (.stopping(let key, let lastSound), .interrupted(let other)) where other == key,
            (.stopping(let key, let lastSound), .mouseDown(let other)) where other == key:
            state = .handsFree(lastSound: lastSound)

        case (.stopping(let key, _), .sound(loud: true)):
            state = .stopping(key, lastSound: time)

        default:
            break
        }
        return commands
    }

    /// What time alone decides: a press held past `tapLength` is a hold, and
    /// hands-free with no sound for `silenceLimit` is done.
    private mutating func expire(at time: Double) -> [Command] {
        guard let deadline, time >= deadline else { return [] }
        switch state {
        case .pressing(let key, let since, let pid):
            state = .holding(key, since: since)
            return pid == nil ? [] : [.listen]
        case .handsFree, .stopping:
            state = .idle
            return [.finish]
        default:
            return []
        }
    }

    private func isLone(_ key: Key) -> Bool {
        switch (layout, key) {
        case (.oneKey(let lone), _): lone
        case (.twoKeys(let holdLone, _), .hold): holdLone
        case (.twoKeys(_, let tapLone), _): tapLone
        }
    }

    /// Whether a long press of `key` holds to talk.
    private func canHold(_ key: Key) -> Bool {
        switch layout {
        case .oneKey: key == .main
        case .twoKeys: key == .hold
        }
    }

    /// Whether a release of `key` (before `tapLength`, with one key) goes hands-free.
    private func canTap(_ key: Key) -> Bool {
        switch layout {
        case .oneKey: key == .main
        case .twoKeys: key == .tap
        }
    }
}
