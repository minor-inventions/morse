import Foundation

/// The text model on this Mac that cleanup runs on.
public protocol LocalTextEngine: Sendable {
    var isInstalled: Bool { get }
    /// Whether a request would start writing now, without loading the model first.
    var isReady: Bool { get }
    func prewarm() async
    /// Also reads `instructions` ahead, so requests that send exactly these read only what's new.
    func prewarm(instructions: String) async
    /// Throwing from `receive` stops the writing: `generate` throws the same error.
    func generate(
        instructions: String, prompt: String, limit: Int,
        receive: @escaping @Sendable (String) throws -> Void
    ) async throws
}

extension LocalTextEngine {
    public var isReady: Bool { true }
    public func prewarm(instructions: String) async { await prewarm() }
}

public enum LocalTextModel: String, CaseIterable, Sendable {
    case apple = "apple-intelligence"
    case downloaded = "openwhispr-text-edit-0.8b-v1-q4-k-m"

    /// Only local cleanup selections migrate. Meeting writer IDs stay unchanged.
    public init?(rawValue: String) {
        switch rawValue {
        case "apple-intelligence": self = .apple
        case Self.downloaded.rawValue, "gemma-4-e2b-it-4bit", "qwen3-1.7b-4bit": self = .downloaded
        default: return nil
        }
    }

    public var name: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .downloaded: "OpenWhispr Text Edit 0.8B"
        }
    }
}

extension ModelProviders {
    package var downloadedEngine: (any LocalTextEngine)? {
        cleaner?.isInstalled == true ? cleaner : nil
    }
}

extension ProviderSettings {
    package func canSelectLocalCleanup(_ model: LocalTextModel) -> Bool {
        switch model {
        case .apple: LocalTextModel.appleAvailable
        case .downloaded: accounts.providers.downloadedEngine != nil
        }
    }

    public func selectLocalCleanup(_ model: LocalTextModel) -> Bool {
        guard canSelectLocalCleanup(model) else { return false }
        cleanup.use(.onDevice, model: model.rawValue)
        return true
    }
}
