import Foundation

/// Tidies up a transcript with a language model the user chose: grammar
/// fixed, repetition cut, nothing added. Engines go behind this protocol, so
/// the app never talks to a provider directly.
public protocol Cleanup: Sendable {
    /// Shown in the popover and logs, e.g. "Claude Haiku 5.5".
    var name: String { get }
    /// Returns the cleaned text. Throws `CleanupError`.
    func clean(_ text: String) async throws -> String
}

/// Why cleanup didn't happen. The plain transcript is pasted instead.
public enum CleanupError: Error, Sendable, Equatable {
    /// No API key saved for the chosen provider.
    case noKey
    /// The provider turned the key down (401 or 403).
    case badKey
    /// The provider doesn't know the model (404).
    case badModel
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
    /// Any other error from the server, with its HTTP status.
    case server(Int)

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
        case .badKey: "\(provider) didn't accept your key. Check it in Settings."
        case .badModel: "\(provider) doesn't have that model. Pick another in Settings."
        case .busy: "\(provider) is busy, or your account is out of credit."
        case .offline: "you're offline."
        case .unreachable: "couldn't reach \(provider). Check the address in Settings."
        case .timeout: "\(provider) took too long."
        case .refused: "the model declined."
        case .unusable: "the model's reply didn't look like your words."
        case .server(let status): "\(provider) had a problem (error \(status))."
        }
    }
}
