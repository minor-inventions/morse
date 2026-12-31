import Foundation
import MorseCore
import MorseModels

/// Tidies up a transcript with a language model the user chose: grammar
/// fixed, repetition cut, nothing added. Engines go behind this protocol, so
/// the app never talks to a provider directly.
public protocol Cleanup: Sendable {
    /// Shown in the popover and logs, e.g. "Claude Haiku 5.5".
    var name: String { get }
    /// Returns the cleaned text. Throws `CleanupError`. `firstText` is called
    /// once, as soon as the model starts writing its reply, so a request that
    /// is stuck in the provider's queue can be told from one that's writing.
    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String
    /// Whether a second, identical request may go out when the first is slow
    /// to start (`clean(_:backupAfter:)`). Not for a model on this Mac: it
    /// would only queue behind the first and slow both down.
    var allowsBackup: Bool { get }
    /// Whether its replies may change words, rather than only leave out what `CleanupGate` finds.
    var rewords: Bool { get }
    /// Finish public discovery before timing a slow inference request.
    func preparedForCleanup(sleeper: any Sleeper) async throws -> Self
}

extension Cleanup {
    public var allowsBackup: Bool { false }
    public var rewords: Bool { true }
    public func preparedForCleanup(sleeper: any Sleeper) async throws -> Self { self }

    /// Returns the cleaned text. Throws `CleanupError`.
    public func clean(_ text: String) async throws -> String {
        try await clean(text, firstText: {})
    }
}

/// Stands in when cleanup isn't set up, so the pipeline pastes the plain text
/// and says why. Sends nothing anywhere.
public struct Unavailable: Cleanup {
    public let reason: CleanupError
    public var name: String { "Cleanup" }
    public init(_ reason: CleanupError) { self.reason = reason }
    public func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        throw reason
    }
}
