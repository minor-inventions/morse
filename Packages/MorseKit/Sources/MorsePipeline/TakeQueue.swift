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

/// One mic and one final pipeline. Reserve each place on release, before
/// stopping the recorder asynchronously. A microphone interruption gets
/// exclusive use until its only copy has been offered to the user.
public struct TakeQueue<Job> {
    private struct Released {
        let id: Int
        let start: Route.Start
        var interrupted = false
        var job: Job?
    }
    private let overlap: Bool
    private var released: [Released] = []
    public private(set) var lastID = 0
    public private(set) var recording: Int?
    public private(set) var processing: Int?
    public var isEmpty: Bool { recording == nil && released.isEmpty }
    public var hasWaiting: Bool { released.contains { $0.id != processing } }
    /// Switching the route is immediate. Screen reads and early questions must wait.
    public var canPrepareQuestion: Bool { recording != nil && released.isEmpty }
    public var pendingProblem: Problem?

    public init(overlap: Bool = false) {
        self.overlap = overlap
    }

    /// Only the last clipboard write can promise that the text is still there.
    public mutating func notice(problem: Problem? = nil, landed: Bool = false) -> Problem? {
        if let problem {
            pendingProblem = problem
        } else if landed {
            switch pendingProblem {
            case .pasteAppChanged, .pasteAppUnknown, .pasteNotAllowed: pendingProblem = .earlierDictation
            default: break
            }
        }
        guard recording == nil, !hasWaiting else { return nil }
        defer { pendingProblem = nil }
        return pendingProblem
    }

    public mutating func begin(_ start: Route.Start) -> Int? {
        guard recording == nil, released.count < 2 else { return nil }
        if let first = released.first {
            guard overlap, processing == first.id, !first.interrupted, !first.start.asks, !start.asks else {
                return nil
            }
        }
        lastID += 1
        recording = lastID
        return lastID
    }

    public mutating func release(_ id: Int, as start: Route.Start) {
        guard recording == id else { return }
        recording = nil
        released.append(Released(id: id, start: start))
    }

    public func awaitingAudio(_ id: Int) -> Bool {
        processing != id && released.contains { $0.id == id && $0.job == nil }
    }

    public mutating func supply(_ job: Job, for id: Int, interrupted: Bool = false) {
        guard processing != id, let index = released.firstIndex(where: { $0.id == id }), released[index].job == nil
        else { return }
        released[index].interrupted = interrupted
        released[index].job = job
    }

    public mutating func next() -> Job? {
        guard processing == nil, let job = released.first?.job else { return nil }
        processing = released[0].id
        released[0].job = nil
        return job
    }

    @discardableResult
    public mutating func remove(_ id: Int) -> Bool {
        if recording == id {
            recording = nil
            return true
        }
        guard let index = released.firstIndex(where: { $0.id == id }) else { return false }
        if processing == id { processing = nil }
        released.remove(at: index)
        return true
    }
}
