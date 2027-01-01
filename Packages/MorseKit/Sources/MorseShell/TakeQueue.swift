import MorseContext
import MorseTextCore

/// One privacy decision shared by the recording and the released job. Leaving a password
/// field can't undo it.
@MainActor
public final class TakePrivacy {
    public let front: FrontApp?
    public private(set) var passwordField = false
    public private(set) var secureInput = false
    public var secret: Bool { passwordField || secureInput }
    public private(set) var pastePID: Int32?

    public init(front: FrontApp?) {
        self.front = front
        pastePID = front?.pid
    }

    public func check(current: FrontApp?, passwordField: Bool, secureInput: (FrontApp?) -> Bool) -> Bool {
        if !secret {
            self.passwordField = passwordField
            self.secureInput = secureInput(front) || (current?.pid != front?.pid && secureInput(current))
        }
        // Returning to the original app can't authorize a password spoken elsewhere.
        if secret, current?.pid != front?.pid { pastePID = nil }
        return secret
    }
}

/// One take at a time: it records, is released when the key comes up (before the recorder
/// stops, asynchronously), then runs through the final pipeline. The next take can start once
/// this one is done. Decided in Core (take.blood), for Omarchy too. This holds what was recorded.
public struct TakeQueue<Job> {
    private enum Event: UInt32 { case begin, noMic, stalled, release, cancel, closed, closedWithHole }

    /// Core's, kept here between events: the latest take, and what it's doing.
    private var machine: [UInt64] = [0, 0]
    private var job: Job?

    public init() {}

    private mutating func tell(_ event: Event, _ id: Int = 0) -> UInt64 {
        morse_text_take(event.rawValue, UInt64(id), &machine, machine.count)
    }

    public var lastID: Int { Int(machine[0]) }
    public var isEmpty: Bool { machine[1] == 0 }
    public var recording: Int? { machine[1] == 1 ? lastID : nil }
    private var closing: Bool { machine[1] == 2 || machine[1] == 3 }
    private var writing: Bool { machine[1] == 4 || machine[1] == 5 }
    public var processing: Int? { writing && job == nil ? lastID : nil }
    /// The microphone broke off, so it's only part of what was said: to copy, never to paste.
    public var isPartial: Bool { machine[1] == 5 }

    public mutating func begin() -> Int? { tell(.begin) == 1 ? lastID : nil }

    /// `stalled` if the microphone went away, rather than the user being done.
    public mutating func release(_ id: Int, stalled: Bool = false) { _ = tell(stalled ? .stalled : .release, id) }

    public func awaitingAudio(_ id: Int) -> Bool { closing && id == lastID }

    /// `hole` if some of the sound is missing.
    public mutating func supply(_ job: Job, for id: Int, hole: Bool = false) {
        if tell(hole ? .closedWithHole : .closed, id) != 0 { self.job = job }
    }

    public mutating func next() -> Job? {
        defer { job = nil }
        return job
    }

    /// It's over, however it ended.
    @discardableResult
    public mutating func remove(_ id: Int) -> Bool {
        guard tell(.cancel, id) != 0 else { return false }
        job = nil
        return true
    }
}
