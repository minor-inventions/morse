import Foundation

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
}

extension Cleanup {
    public var allowsBackup: Bool { false }

    /// Returns the cleaned text. Throws `CleanupError`.
    public func clean(_ text: String) async throws -> String {
        try await clean(text, firstText: {})
    }
}

/// Why cleanup didn't happen. The plain transcript is pasted instead.
public enum CleanupError: Error, Sendable, Equatable {
    /// No provider picked yet, or no API key saved for it.
    case noKey
    case planAccess, planLimit, localUnavailable
    /// The model on this Mac was still loading when the dictation ended: pasted as said,
    /// rather than waiting. The load goes on, so the next dictation is cleaned.
    case loading
    /// A provider is picked but no model.
    case noModel
    /// The server address in Settings isn't a usable https URL (or http on this Mac).
    case badAddress
    /// The provider turned the key down (401 or 403).
    case badKey
    /// The provider doesn't know the model, or the address is wrong (404).
    case badModel
    /// OpenRouter has no zero-retention provider for the model. Morse never
    /// drops the flag to make it work.
    case noZeroRetention
    /// Too many requests, or the account is out of credit (429).
    case busy
    /// No internet connection.
    case offline
    /// The server didn't answer: wrong base URL, or Ollama isn't running.
    case unreachable
    /// No answer in time.
    case timeout
    /// The model declined.
    case refused
    /// The reply was empty, cut off, or longer than what was said (cleanup never adds).
    case unusable
    /// The reply changed code, a number or a negation (`MeaningGuard`).
    case changedMeaning
    /// Any other error from the server, with its HTTP status.
    case server(Int)

    /// Whether the user has to change something in Settings, as opposed to a
    /// passing problem or cleanup simply not being set up yet.
    public var needsAttention: Bool {
        switch self {
        case .badKey, .badModel, .badAddress, .noModel, .noZeroRetention, .planAccess, .planLimit, .localUnavailable:
            true
        default: false
        }
    }

    /// What the popover says. The plain text was pasted either way.
    public func message(provider: String) -> String {
        switch self {
        case .noKey: return "Add a key in Settings to clean up."
        default: return "Pasted without cleanup: \(reason(provider: provider))"
        }
    }

    private func reason(provider: String) -> String {
        switch self {
        case .noKey: "no key."
        case .planAccess: "check ChatGPT plan access in Settings."
        case .planLimit:
            "ChatGPT usage limit reached. Review your plan or this app’s limit in ChatGPT settings."
        case .localUnavailable: "the local model isn’t available. Check Cleanup in Settings."
        case .loading: "\(provider) was still loading. The next dictation will be cleaned."
        case .noModel: "pick a cleanup model in Settings."
        case .badAddress: "the server address in Settings doesn't look right."
        case .badKey: "\(provider) didn't accept your key. Check it in Settings."
        case .badModel: "\(provider) couldn't find that model. Check the model in Settings."
        case .noZeroRetention:
            "\(provider) has no zero-retention provider for that model. Pick another model in Settings."
        case .busy: "\(provider) is busy, or your account is out of credit."
        case .offline: "you're offline."
        case .unreachable: "couldn't reach \(provider). Try again."
        case .timeout: "\(provider) took too long."
        case .refused: "the model declined."
        case .unusable: "the model's reply didn't look like your words."
        case .changedMeaning: "the model changed code, a number, or a word like “not” or “without”."
        case .server(let status): "\(provider) had a problem (error \(status))."
        }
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
