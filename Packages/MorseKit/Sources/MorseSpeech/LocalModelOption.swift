import Foundation
import MorseModels
import MorseVoice

/// A row is a choice. Storage, verification and removal belong to the underlying download.
public enum LocalModelOption: Hashable, Sendable {
    case speech(SpeechModel), cleanup(LocalTextModel), voice(LocalVoice), search

    public static let speechOptions: [Self] = [
        .speech(.clean), .speech(.verbatim), .speech(.multilingual), .speech(.ultra), .speech(.cohereNano),
    ]

    public var choice: ProviderChoice? {
        switch self {
        case .speech(let model): .speech(model)
        case .cleanup(let model): .localCleanup(model)
        case .voice(let voice): .voice(voice)
        case .search: nil
        }
    }

    public var asset: LocalAsset { choice?.asset ?? .appSearch }

    public var title: String {
        if case .speech(let model) = self { return model.name }
        return asset.name
    }
}

/// Rebuild at confirmation time. An active engine can differ from the saved selection mid-switch.
public struct LocalModelUse {
    public private(set) var protected: Set<LocalAsset> = []

    public init(
        chosen: SpeechModel, active: SpeechModel?, loading: SpeechModel?, cleanup: ProviderChoice,
        assistantOn: Bool, loadingVoice: Bool
    ) {
        for speech in [chosen, active, loading].compactMap({ $0 }) {
            protected.insert(LocalModelOption.speech(speech).asset)
        }
        if let asset = cleanup.asset { protected.insert(asset) }
        if assistantOn || loadingVoice { protected.insert(.voice(.kokoro)) }
    }
}
