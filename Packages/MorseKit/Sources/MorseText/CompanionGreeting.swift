import MorseTextCore

public struct CompanionGreeting: Sendable {
    private var clicks: UInt64 = 0
    private var greetings: UInt64 = 0
    public private(set) var mirrored = false
    public var dizzy: Bool { clicks == 3 }

    public init() {}

    /// Whether to start a new timeline. Extra clicks do not restart a wobble.
    public mutating func click(active: Bool) -> Bool {
        let wasDizzy = dizzy
        clicks = morse_text_greeting(clicks, active ? 1 : 0)
        if !active {
            greetings += 1
            mirrored = morse_text_mirror(greetings) == 1
        }
        return !active || (dizzy && !wasDizzy)
    }
}

public enum CompanionTiming: UInt64, Sendable {
    case quiet, hold, scratch, glance, nod, dizzy, signalUnit, wink

    public var duration: Duration { .milliseconds(morse_text_timing(rawValue)) }
    public var seconds: Double { Double(morse_text_timing(rawValue)) / 1000 }
}

public enum CompanionSignal: UInt64, CaseIterable, Sendable {
    case hi, ok, m

    public var units: [Bool] {
        var result = Core.result("signal", room: 32) { morse_text_signal(rawValue, $0, $1) }
        return result?.string().map { $0 == "1" } ?? []
    }
}
