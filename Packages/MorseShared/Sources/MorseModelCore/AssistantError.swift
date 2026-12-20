import Foundation

/// Why the assistant's model gave nothing. Do it says which, never what was asked.
public enum AssistantError: Error, Sendable, Equatable {
    /// No model picked, or no key saved for the provider.
    case notSetUp(String)
    case badKey
    /// The provider doesn't know the model (404).
    case badModel
    case busy
    case offline
    /// Nothing answered.
    case unreachable
    case timeout
    case refused
    /// The reply stopped part-way (the connection dropped, or an error mid-stream).
    case cutOff
    case server(Int)

    public init(_ error: CleanupError) {
        switch error {
        case .planAccess, .planLimit, .localUnavailable: self = .notSetUp(error.message(provider: "Cleanup"))
        case .noKey: self = .notSetUp("Add a key for the assistant in Settings.")
        case .noModel: self = .notSetUp("Pick a model for the assistant in Settings.")
        case .badAddress: self = .notSetUp("Check the assistant's provider in Settings.")
        case .badKey: self = .badKey
        case .badModel: self = .badModel
        case .busy: self = .busy
        case .offline: self = .offline
        case .unreachable: self = .unreachable
        case .timeout: self = .timeout
        case .refused: self = .refused
        case .server(let status): self = .server(status)
        case .noZeroRetention: self = .notSetUp("No compatible zero-retention route. Check the model in Settings.")
        case .unusable, .changedMeaning: self = .cutOff
        }
    }

    /// What Morse says, short, in place of a reply.
    public func spoken(provider: String) -> String {
        switch self {
        case .notSetUp(let message): message
        case .badKey: "\(provider) didn't accept your key."
        case .badModel: "\(provider) couldn't find that model."
        case .busy: "\(provider) is busy, or your account is out of credit."
        case .offline: "You're offline."
        case .unreachable: "I couldn't reach \(provider)."
        case .timeout: "\(provider) took too long."
        case .refused: "The model declined."
        case .cutOff: "The reply was cut off."
        case .server(let status): "\(provider) had a problem, error \(status)."
        }
    }
}
