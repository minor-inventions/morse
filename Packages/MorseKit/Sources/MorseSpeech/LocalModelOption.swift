import Foundation
import MorseModels

/// A row is a choice. Storage, verification and removal belong to the underlying download.
public enum LocalModelOption: Hashable, Sendable {
    case speech(SpeechModel), cleanup(LocalTextModel), search

    public static func speechOptions(ultraMode: UltraMode) -> [Self] {
        [.speech(.clean), .speech(.verbatim), .speech(ultraMode.model), .speech(.cohereNano), .speech(.tinyASR)]
    }

    public static var cleanupOptions: [Self] {
        LocalTextModel.appleAvailable ? [.cleanup(.apple), .cleanup(.downloaded)] : [.cleanup(.downloaded)]
    }

    public var choice: ProviderChoice? {
        switch self {
        case .speech(let model): .speech(model)
        case .cleanup(let model): .localCleanup(model)
        case .search: nil
        }
    }

    public var asset: LocalAsset { choice?.asset ?? .appSearch }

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
