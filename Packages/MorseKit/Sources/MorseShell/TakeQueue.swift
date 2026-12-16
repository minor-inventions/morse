import MorseContext
import MorseCore

/// One privacy decision shared by the recording, any early question and the
/// released job. Leaving a password field or switching routes can't undo it.
@MainActor
public final class TakePrivacy {
    public let front: FrontApp?
    public private(set) var passwordField = false
    public private(set) var secureInput = false
    public var secret: Bool { passwordField || secureInput }
    public private(set) var pastePID: Int32?
    public private(set) var privateScreen: Bool

    public init(front: FrontApp?) {
        self.front = front
        pastePID = front?.pid
        privateScreen = ScreenPrivacy.verdict(front: front, secureInput: false, passwordField: false) == .privateScreen
    }

    public func check(current: FrontApp?, passwordField: Bool, secureInput: (FrontApp?) -> Bool) -> Bool {
        if !secret {
            self.passwordField = passwordField
            self.secureInput = secureInput(front) || (current?.pid != front?.pid && secureInput(current))
        }
        // Returning to the original app can't authorize a password spoken elsewhere.
        if secret, current?.pid != front?.pid { pastePID = nil }
        // An unlocked password manager rules out Ask even without a secure field.
        privateScreen =
            privateScreen
            || ScreenPrivacy.verdict(front: current, secureInput: self.secureInput, passwordField: self.passwordField)
                == .privateScreen
        return secret
    }
}

/// One take at a time: it records, is released when the key comes up (before the
/// recorder stops, asynchronously), then runs through the final pipeline. The next take
/// can start once this one is done.
public struct TakeQueue<Job> {
    private struct Released {
        let id: Int
        var job: Job?
    }
    private var released: Released?
    public private(set) var lastID = 0
    public private(set) var recording: Int?
    public private(set) var processing: Int?
    public var isEmpty: Bool { recording == nil && released == nil }
    /// A question is prepared (a screen read, an early answer) only while it records.
    public var canPrepareQuestion: Bool { recording != nil }

    public init() {}

    public mutating func begin() -> Int? {
        guard isEmpty else { return nil }
        lastID += 1
        recording = lastID
        return lastID
    }

    public mutating func release(_ id: Int) {
        guard recording == id else { return }
        recording = nil
        released = Released(id: id)
    }

    public func awaitingAudio(_ id: Int) -> Bool {
        processing != id && released?.id == id && released?.job == nil
    }

    public mutating func supply(_ job: Job, for id: Int) {
        guard awaitingAudio(id) else { return }
        released?.job = job
    }

    public mutating func next() -> Job? {
        guard processing == nil, let released, let job = released.job else { return nil }
        processing = released.id
        self.released?.job = nil
        return job
    }

    @discardableResult
    public mutating func remove(_ id: Int) -> Bool {
        if recording == id {
            recording = nil
            return true
        }
        guard released?.id == id else { return false }
        if processing == id { processing = nil }
        released = nil
        return true
    }
}
