import Foundation
import MorseModels

/// A row is a choice. Storage, verification and removal belong to the underlying download.
public enum LocalModelOption: Hashable, Sendable {
    case speech(SpeechModel), cleanup(LocalTextModel), gemma, search

    public static var speechOptions: [Self] { SpeechModel.all.map(Self.speech) }

    public static var cleanupOptions: [Self] {
        LocalTextModel.appleAvailable ? [.cleanup(.apple), .cleanup(.downloaded)] : [.cleanup(.downloaded)]
    }

    public var choice: ProviderChoice? {
        switch self {
        case .speech(let model): .speech(model)
        case .cleanup(let model): .localCleanup(model)
        case .gemma, .search: nil
        }
    }

    public var asset: LocalAsset { self == .gemma ? .gemma : choice?.asset ?? .appSearch }

    public var title: String { asset.name }
}

/// Rebuild at confirmation time. An active engine can differ from the saved selection mid-switch.
public struct LocalModelUse {
    public private(set) var protected: Set<LocalAsset> = []

    public init(
        chosen: SpeechModel, active: SpeechModel?, loading: SpeechModel?, cleanup: ProviderChoice
    ) {
        for speech in [chosen, active, loading].compactMap({ $0 }) {
            protected.insert(LocalModelOption.speech(speech).asset)
        }
        if let asset = cleanup.asset { protected.insert(asset) }
    }
}
