import Foundation
import FoundationModels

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
    /// Gemma 4 E2B, which Morse downloads (`DownloadedText`).
    case downloaded = "gemma-4-e2b-it-4bit"

    /// Settings saved while Qwen3 1.7B was the downloaded model still name it.
    public init?(rawValue: String) {
        switch rawValue {
        case "apple-intelligence": self = .apple
        case "gemma-4-e2b-it-4bit", "qwen3-1.7b-4bit": self = .downloaded
        default: return nil
        }
    }

    public var name: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .downloaded: "Gemma 4 E2B"
        }
    }

    public static var appleAvailable: Bool {
        guard #available(macOS 26, *) else { return false }
        return SystemLanguageModel.default.availability == .available
    }
}

extension ModelProviders {
    package var downloadedEngine: (any LocalTextEngine)? {
        localText?.isInstalled == true ? localText : nil
    }
}

extension ProviderSettings {
    package func canSelectLocalCleanup(_ model: LocalTextModel) -> Bool {
        switch model {
        case .apple: LocalTextModel.appleAvailable
        case .downloaded: assistant.providers.downloadedEngine != nil
        }
    }

    public func selectLocalCleanup(_ model: LocalTextModel) -> Bool {
        guard canSelectLocalCleanup(model) else { return false }
        cleanup.use(.onDevice, model: model.rawValue)
        return true
    }
}
