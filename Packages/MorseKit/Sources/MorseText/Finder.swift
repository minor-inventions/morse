import MorseTextCore

/// What the search panel asks, which result is chosen and what Return opens, decided in Core (finder.blood), for
/// Omarchy too. Times are milliseconds on any clock that only goes forward.
public struct Finder: Sendable {
    public enum Event: Sendable {
        case typed(String)
        case tick
        /// How many results a search has, or nil if it failed.
        case found(search: UInt64, Int?)
        /// The same, with a slower answer still to come as `found`.
        case early(search: UInt64, Int)
        /// How many are there without a search. They come before what's found.
        case ready(Int)
        case up, down, submit
        case click(Int)
        case escape
        /// There's something else to search than before.
        case changed
        /// The results still count, but the search can give a better answer now.
        case refresh
    }

    public enum Command: Equatable, Sendable {
        case ask(search: UInt64)
        case open(Int)
        case close
    }

    /// Core's, kept here between events.
    private var machine = [UInt64](repeating: 0, count: 7)
    public private(set) var text = ""

    public init() {}

    public var ready: Int { Int(machine[0]) }
    public var found: Int { Int(machine[1]) }
    /// The user picked `chosen`, rather than it being the first.
    public var picked: Bool { machine[6] & 8 != 0 }
    public var chosen: Int { Int(machine[2]) }
    public var failed: Bool { machine[3] == 3 }
    /// Words have answered, and a better answer is still to come.
    public var early: Bool { machine[6] & 16 != 0 }
    /// An answer to what's typed is still to come.
    public var looking: Bool { wakes != nil || machine[6] & 17 != 0 }
    /// When to send a tick.
    public var wakes: UInt64? { machine[5] == 0 ? nil : machine[5] - 1 }

    /// Whether the answer to a search is still wanted.
    public func awaits(_ search: UInt64) -> Bool { morse_text_finder_awaits(search, machine, machine.count) == 1 }

    public mutating func handle(_ event: Event, at now: UInt64) -> [Command] {
        var number: UInt64 = 0
        var count: UInt64 = 0
        let before = text
        let kind: UInt32
        switch event {
        case .typed(let typed): (kind, text) = (0, typed)
        case .tick: kind = 1
        case .found(let search, let results):
            (kind, number, count) = (results == nil ? 3 : 2, search, UInt64(results ?? 0))
        case .early(let search, let results): (kind, number, count) = (12, search, UInt64(results))
        case .ready(let results): (kind, count) = (4, UInt64(results))
        case .up: kind = 5
        case .down: kind = 6
        case .submit: kind = 7
        case .click(let index): (kind, number) = (8, UInt64(index))
        case .escape: kind = 10
        case .changed: kind = 11
        case .refresh: kind = 13
        }
        var said = Core.with(before) { old, oldCount in
            Core.with(text) { new, newCount in
                morse_text_finder(kind, number, count, old, oldCount, new, newCount, now, &machine, machine.count)
            }
        }
        var commands: [Command] = []
        while said != 0 {
            switch said & 3 {
            case 1: commands.append(.ask(search: machine[4]))
            case 2: commands.append(.open(chosen))
            default: commands.append(.close)
            }
            said >>= 2
        }
        return commands
    }
}
