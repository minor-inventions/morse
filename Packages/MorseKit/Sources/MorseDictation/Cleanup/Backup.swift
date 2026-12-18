import Foundation
import MorseCore
import MorseModels
import Synchronization

/// How one cleanup went, for the log and the popover: times only, never text.
public struct CleanupRun: Sendable, Equatable {
    /// From sending to the first piece of the reply that was used, or nil if
    /// the reply had no text.
    public var firstText: Duration?
    public var backup: Backup

    public init(firstText: Duration?, backup: Backup) {
        self.firstText = firstText
        self.backup = backup
    }

    public enum Backup: Sendable, Equatable {
        /// The first request started writing in time.
        case notSent
        /// A second request went out and the first one still finished first.
        case lost
        /// A second request went out and its reply is the one used.
        case won
    }
}

extension Cleanup {
    /// Cleans `text` up, sending the same request a second time if the first
    /// hasn't started writing within `backupAfter`; whichever reply finishes
    /// first is used and the other is cancelled.
    /// Providers mostly start writing in about half a second, but now and
    /// then a request sits in their queue for two or three; a second request
    /// rarely sits as long. Nil `backupAfter` sends one request only.
    /// `backupSent` is called when the backup goes out, so a cleanup that
    /// then fails or times out can still say it tried. `sleeper` times the backup; tests
    /// pass one they move by hand.
    public func clean(
        _ text: String, backupAfter: Duration?, backupSent: @escaping @Sendable () -> Void = {},
        sleeper: any Sleeper = .real
    ) async throws -> (String, CleanupRun) {
        let ready = try await preparedForCleanup(sleeper: sleeper)
        try Task.checkCancellation()
        let started = sleeper.now
        let race = Race(sleeper)
        guard let backupAfter else {
            let reply = try await ready.clean(text) { race.wrote(.first) }
            return (reply, race.run(winner: .first, from: started))
        }
        return try await withThrowingTaskGroup(of: Finish.self) { group in
            group.addTask {
                let result = await Self.result { try await ready.clean(text) { race.wrote(.first) } }
                race.firstFinished()
                return .first(result)
            }
            group.addTask {
                try? await sleeper.sleep(for: backupAfter)
                guard !Task.isCancelled, race.startBackup() else { return .noBackup }
                backupSent()
                return .backup(await Self.result { try await ready.clean(text) { race.wrote(.backup) } })
            }
            var firstFailure: CleanupError?
            var backupFailure: CleanupError?
            while let finish = try await group.next() {
                switch finish {
                case .noBackup:
                    continue
                case .first(.success(let reply)):
                    group.cancelAll()
                    return (reply, race.run(winner: .first, from: started))
                case .backup(.success(let reply)):
                    group.cancelAll()
                    return (reply, race.run(winner: .backup, from: started))
                case .first(.failure(let error)):
                    // A wrong key or model fails fast: no point sending it again.
                    guard race.backupSent else {
                        group.cancelAll()
                        throw error
                    }
                    firstFailure = error
                case .backup(.failure(let error)):
                    backupFailure = error
                }
            }
            // Both failed: the first request's reason, as without a backup.
            throw firstFailure ?? backupFailure ?? CleanupError.unusable
        }
    }

    private static func result(_ work: () async throws -> String) async -> Result<String, CleanupError> {
        do {
            return .success(try await work())
        } catch let error as CleanupError {
            return .failure(error)
        } catch {
            return .failure(.unreachable)
        }
    }
}

private enum Finish: Sendable {
    case first(Result<String, CleanupError>)
    case backup(Result<String, CleanupError>)
    case noBackup
}

private enum Request { case first, backup }

/// What the two requests have done so far. Their tasks update it from any thread.
private final class Race: Sendable {
    private struct State {
        var wrote: [Request: ContinuousClock.Instant] = [:]
        var firstFinished = false
        var backupSent = false
    }
    private let state = Mutex(State())
    private let sleeper: any Sleeper

    init(_ sleeper: any Sleeper) { self.sleeper = sleeper }

    func wrote(_ request: Request) {
        let now = sleeper.now
        state.withLock { if $0.wrote[request] == nil { $0.wrote[request] = now } }
    }

    func firstFinished() { state.withLock { $0.firstFinished = true } }

    /// True if the backup should go out now: the first request hasn't
    /// written anything or finished. Decided under the same lock those are
    /// recorded under, so a first request that fails just as the timer fires
    /// is either answered by the backup or reported, never neither.
    func startBackup() -> Bool {
        state.withLock { state in
            guard state.wrote[.first] == nil, !state.firstFinished else { return false }
            state.backupSent = true
            return true
        }
    }

    var backupSent: Bool { state.withLock { $0.backupSent } }

    func run(winner: Request, from started: ContinuousClock.Instant) -> CleanupRun {
        state.withLock { state in
            CleanupRun(
                firstText: state.wrote[winner].map { started.duration(to: $0) },
                backup: !state.backupSent ? .notSent : winner == .backup ? .won : .lost)
        }
    }
}
